part of 'chang_e_painters.dart';

// =============================================================================
// THE 2.5D PUPPET RIG — driven by the client's tracked video choreography.
//
// The painting is skin-deformed by a nine-bone 2D skeleton (pelvis, chest,
// head+crown, upper arm + forearm for each side, plus procedurally driven skirt
// panels and ribbon tails) and every bone is retargeted from the MediaPipe
// motion timeline in `chang_e_motion.dart`. Nothing here is hand-choreographed:
// the pose at second t is the dancer's pose at second t of the client's video.
//
//   pelvis  ← hipX / hipY (translate), hipTurn (counter-rotation), bodyTurn (yaw)
//   chest   ← lean (torso lean), torsoTwist (shoulder-line tilt)
//   head    ← headTilt (roll), headTurn (yaw shear of the crown)
//   L arm   ← lShoulder (upper arm), lElbow (forearm) — the painted moon and its
//             branch hang off this hand, so they ride the forearm rigidly
//   R arm   ← rShoulder (upper arm), rElbow (forearm)
//   skirt   ← travelling hem wave whose amplitude/phase follow the hip curves
//             with a phase delay toward the bottom edge (whip / cloth lag)
//   ribbons ← phase-delayed trailing wave driven by torsoTwist and lean
//
// Because the whole figure is ONE continuous mesh, the rig has no seams; the
// tracked bones set the pose and the procedural cloth pass keeps the silk and
// ribbons flowing between them. Buffers are allocated once per painter and
// mutated in place; only the `ui.Vertices.raw` handle is created per frame.
// =============================================================================

/// 2D affine transform: x' = a·x + c·y + e, y' = b·x + d·y + f.
class _Affine {
  const _Affine(this.a, this.b, this.c, this.d, this.e, this.f);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  /// Local rotation + horizontal scale + translation about [pivot].
  factory _Affine.local({
    required double cosA,
    required double sinA,
    required double pivotX,
    required double pivotY,
    double scaleX = 1,
    double tx = 0,
    double ty = 0,
  }) {
    final a = cosA * scaleX;
    final b = sinA * scaleX;
    final c = -sinA;
    final d = cosA;
    return _Affine(
      a,
      b,
      c,
      d,
      pivotX - a * pivotX - c * pivotY + tx,
      pivotY - b * pivotX - d * pivotY + ty,
    );
  }

  /// `this ∘ child` — applies [child] first, then this transform.
  _Affine compose(_Affine child) => _Affine(
        a * child.a + c * child.b,
        b * child.a + d * child.b,
        a * child.c + c * child.d,
        b * child.c + d * child.d,
        a * child.e + c * child.f + e,
        b * child.e + d * child.f + f,
      );

  double applyX(double x, double y) => a * x + c * y + e;
  double applyY(double x, double y) => b * x + d * y + f;

  /// Component-wise blend toward [other] (used to damp the hand-held moon, so
  /// it drifts with the hand instead of being a rigid displaced patch).
  _Affine lerpTo(_Affine other, double t) => _Affine(
        a + (other.a - a) * t,
        b + (other.b - b) * t,
        c + (other.c - c) * t,
        d + (other.d - d) * t,
        e + (other.e - e) * t,
        f + (other.f - f) * t,
      );
}

const double _kTwoPi = math.pi * 2;

/// Retargeted dance pose in art-space units (pixels / radians), computed from
/// the tracked curves. All values are already scaled for the painting.
class _RigPose {
  const _RigPose({
    required this.hipDx,
    required this.hipDy,
    required this.hipRoll,
    required this.bodyScaleX,
    required this.bodyRoll,
    required this.chestRoll,
    required this.chestScaleX,
    required this.headRoll,
    required this.headYaw,
    required this.lShoulder,
    required this.lElbow,
    required this.lWristX,
    required this.lWristY,
    required this.rShoulder,
    required this.rElbow,
    required this.rWristX,
    required this.rWristY,
    required this.skirtAmp,
    required this.skirtPhase,
    required this.skirtDelay,
    required this.ribbonAmp,
    required this.ribbonPhase,
    required this.breathe,
    required this.tracked,
  });

  final double hipDx;
  final double hipDy;
  final double hipRoll;
  final double bodyScaleX;
  final double bodyRoll;
  final double chestRoll;
  final double chestScaleX;
  final double headRoll;
  final double headYaw;
  final double lShoulder;
  final double lElbow;
  final double lWristX;
  final double lWristY;
  final double rShoulder;
  final double rElbow;
  final double rWristX;
  final double rWristY;
  final double skirtAmp;
  final double skirtPhase;
  final double skirtDelay;
  final double ribbonAmp;
  final double ribbonPhase;
  final double breathe;

  /// True when the tracked timeline was decoded (fallback sway otherwise).
  final bool tracked;
}

class ChangEArtPainter extends CustomPainter {
  ChangEArtPainter(this.animation)
      : super(
          repaint: Listenable.merge(<Listenable>[
            animation,
            ChangEArt.changes,
            ChangEMotion.changes,
          ]),
        );

  final Animation<double> animation;

  static const int _cols = 34;
  static const int _rows = 44;
  static const int _vCols = _cols + 1;
  static const int _vRows = _rows + 1;
  static const int _vertexCount = _vCols * _vRows;
  static const int _triangleCount = _cols * _rows * 2;

  // ---- art-space skeleton pivots (normalised 0..1 of the painting) --------
  static const double _hipU = 0.50, _hipV = 0.62;
  static const double _chestU = 0.50, _chestV = 0.42;
  static const double _neckU = 0.49, _neckV = 0.285;
  static const double _lShoulderU = 0.415, _lShoulderV = 0.355;
  static const double _lElbowU = 0.360, _lElbowV = 0.395;
  static const double _rShoulderU = 0.595, _rShoulderV = 0.355;
  static const double _rElbowU = 0.610, _rElbowV = 0.460;

  final Float32List _positions = Float32List(_vertexCount * 2);
  final Float32List _displacement = Float32List(_vertexCount * 2);
  final Uint16List _indices = _buildIndices();
  final Float32List _textureCoordinates = _buildTextureCoordinates();

  final Paint _meshPaint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.medium;
  final Paint _sparkPaint = Paint()..blendMode = BlendMode.plus;
  final Paint _fallbackPaint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.medium;

  /// Warm picture-light (additive, radial) — light, never a rectangular scrim.
  static final Paint _haloWarm = Paint()
    ..blendMode = BlendMode.plus
    ..shader = ui.Gradient.radial(
      Offset.zero,
      2.4,
      <Color>[
        _alpha(_Pal.gold, 0.085),
        _alpha(_Pal.gold, 0.060),
        _alpha(_Pal.goldDeep, 0.028),
        _alpha(_Pal.goldDeep, 0.0),
      ],
      <double>[0.0, 0.60, 0.85, 1.0],
    );

  ui.ImageShader? _shader;
  ui.Image? _shaderImage;
  bool _meshUnsupported = false;

  static Float32List _buildTextureCoordinates() {
    final tex = Float32List(_vertexCount * 2);
    var k = 0;
    for (var j = 0; j <= _rows; j++) {
      final v = j / _rows;
      for (var i = 0; i <= _cols; i++) {
        final u = i / _cols;
        tex[k] = u * ChangEArt.sourceWidth;
        tex[k + 1] = v * ChangEArt.visibleHeight;
        k += 2;
      }
    }
    return tex;
  }

  static Uint16List _buildIndices() {
    final indices = Uint16List(_triangleCount * 3);
    var k = 0;
    for (var j = 0; j < _rows; j++) {
      for (var i = 0; i < _cols; i++) {
        final a = j * _vCols + i;
        final b = a + 1;
        final c = a + _vCols;
        final d = c + 1;
        indices[k++] = a;
        indices[k++] = b;
        indices[k++] = c;
        indices[k++] = b;
        indices[k++] = d;
        indices[k++] = c;
      }
    }
    return indices;
  }

  ui.ImageShader _shaderFor(ui.Image image) {
    if (_shader == null || !identical(_shaderImage, image)) {
      _shaderImage = image;
      final matrix = Float64List(16)
        ..[0] = 1
        ..[5] = 1
        ..[10] = 1
        ..[15] = 1;
      _shader = ui.ImageShader(image, TileMode.clamp, TileMode.clamp, matrix);
    }
    return _shader!;
  }

  // ---------------------------------------------------------------- pose
  /// Retargets the tracked motion curves into the painting's skeleton. The
  /// scales are tuned so the painting's limbs move like the reference dancer's
  /// without tearing the painted sleeve geometry.
  _RigPose _poseFor(double t, double w, double h) {
    if (!ChangEMotion.isReady) return _fallbackPose(t, w, h);
    final p = ChangEMotion.poseAt(t);
    final bodyScaleX = (1 - 0.16 * p.bodyTurn).clamp(0.88, 1.10);
    final skirtSwing = p.hipX.abs().clamp(0.0, 1.5);
    final twist = p.torsoTwist.abs().clamp(0.0, 1.5);
    return _RigPose(
      hipDx: p.hipX * 0.020 * w,
      hipDy: p.hipY * 0.018 * h,
      hipRoll: (p.hipTurn * 0.09).clamp(-0.18, 0.18),
      bodyScaleX: bodyScaleX,
      bodyRoll: (p.bodyTurn * 0.025).clamp(-0.05, 0.05),
      chestRoll:
          (p.lean * 0.20 + p.torsoTwist * 0.10).clamp(-0.32, 0.32),
      chestScaleX: (1 - 0.04 * p.torsoTwist).clamp(0.92, 1.08),
      headRoll: (p.headTilt * 0.12 + p.headTurn * 0.03).clamp(-0.10, 0.10),
      headYaw: p.headTurn * 0.010 * w,
      lShoulder: (p.lShoulder * 0.30).clamp(-0.42, 0.42),
      lElbow: (p.lElbow * 0.40).clamp(-0.48, 0.48),
      lWristX: p.lWristX * 0.010 * w,
      lWristY: p.lWristY * 0.009 * h,
      rShoulder: (p.rShoulder * 0.28).clamp(-0.40, 0.40),
      rElbow: (p.rElbow * 0.38).clamp(-0.46, 0.46),
      rWristX: p.rWristX * 0.009 * w,
      rWristY: p.rWristY * 0.008 * h,
      skirtAmp: 0.55 + 0.35 * math.min(1.0, skirtSwing),
      skirtPhase: t * 2.4 + p.hipX * 0.9,
      skirtDelay: 4.6 + twist * 1.4,
      ribbonAmp: 0.60 + 0.55 * math.min(1.0, twist),
      ribbonPhase: t * 3.0 + p.lean * 1.2 + p.torsoTwist * 0.8,
      breathe: math.sin(t * _kTwoPi / 2.9) * 0.003 * h,
      tracked: true,
    );
  }

  /// Calm sway used only while the motion JSON is still decoding (never long).
  _RigPose _fallbackPose(double t, double w, double h) {
    final a = math.sin(t * _kTwoPi / 4.0);
    final b = math.sin(t * _kTwoPi / 2.6 + 0.8);
    return _RigPose(
      hipDx: a * 0.012 * w,
      hipDy: b * 0.008 * h,
      hipRoll: a * 0.05,
      bodyScaleX: 1,
      bodyRoll: 0,
      chestRoll: b * 0.05,
      chestScaleX: 1,
      headRoll: a * 0.05,
      headYaw: 0,
      lShoulder: b * 0.18,
      lElbow: a * 0.12,
      lWristX: 0,
      lWristY: 0,
      rShoulder: -a * 0.14,
      rElbow: b * 0.10,
      rWristX: 0,
      rWristY: 0,
      skirtAmp: 0.7,
      skirtPhase: t * 2.0,
      skirtDelay: 4.4,
      ribbonAmp: 0.8,
      ribbonPhase: t * 2.4,
      breathe: math.sin(t * _kTwoPi / 2.9) * 0.003 * h,
      tracked: false,
    );
  }

  // -------------------------------------------------------------- weights
  /// 1 inside [lo, hi], smoothly fading to 0 across [feather] either side.
  static double _region(double x, double lo, double hi, double feather) {
    if (x <= lo - feather || x >= hi + feather) return 0;
    if (x < lo) return _smooth((x - (lo - feather)) / feather);
    if (x > hi) return _smooth(((hi + feather) - x) / feather);
    return 1;
  }

  /// Elliptical falloff: 1 inside [core], 0 beyond the ellipse edge.
  static double _ellipse(
    double u,
    double v,
    double cu,
    double cv,
    double ru,
    double rv,
    double core,
  ) {
    final d = ((u - cu) / ru).abs() + ((v - cv) / rv).abs();
    if (d >= 1) return 0;
    if (d <= core) return 1;
    return _smooth((1 - d) / (1 - core));
  }

  /// Distance to a capsule segment: 1 inside [radius], fading by [feather].
  static double _capsule(
    double u,
    double v,
    double ax,
    double ay,
    double bx,
    double by,
    double radius,
    double feather,
  ) {
    final dx = bx - ax;
    final dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = 0.0;
    if (len2 > 0) {
      t = (((u - ax) * dx + (v - ay) * dy) / len2).clamp(0.0, 1.0);
    }
    final px = ax + dx * t;
    final py = ay + dy * t;
    final d = math.sqrt((u - px) * (u - px) + (v - py) * (v - py));
    if (d <= radius) return 1;
    return _smooth(_clamp01((radius + feather - d) / feather));
  }

  /// Left upper arm: shoulder → elbow.
  static double _leftUpperWeight(double u, double v) =>
      _capsule(u, v, 0.415, 0.355, 0.365, 0.400, 0.055, 0.055);

  /// Left forearm + hand + the branch it holds (no moon: see [_moonWeight]).
  static double _leftForeWeight(double u, double v) {
    var w = _capsule(u, v, 0.365, 0.400, 0.305, 0.408, 0.050, 0.055);
    w = math.max(w, _capsule(u, v, 0.305, 0.408, 0.210, 0.388, 0.042, 0.055));
    w = math.max(w, _capsule(u, v, 0.210, 0.388, 0.090, 0.340, 0.034, 0.055));
    // Thin stem linking the branch tip to the floating moon.
    w = math.max(w, _capsule(u, v, 0.090, 0.340, 0.150, 0.505, 0.028, 0.055));
    return w;
  }

  /// The painted moon disc: weight is uniform across the whole disc and its
  /// glow (rigid core), then fades softly into the dark background so the
  /// moving orb never shows a hard patch edge.
  static double _moonWeight(double u, double v) =>
      _ellipse(u, v, 0.155, 0.555, 0.200, 0.180, 0.72);

  /// Head + elaborate headdress. The tall crown is a near-rigid column (a box
  /// mask, so its top spike can never shear) that blends into head/hair
  /// ellipses; all motion is small so the painted background behind it only
  /// breathes softly.
  static double _headWeight(double u, double v) {
    final crown = _region(u, 0.375, 0.625, 0.045) *
        _region(v, -0.020, 0.175, 0.050);
    var w = crown;
    w = math.max(w, _ellipse(u, v, 0.490, 0.235, 0.150, 0.125, 0.70));
    w = math.max(w, _ellipse(u, v, 0.490, 0.330, 0.150, 0.100, 0.60));
    return w;
  }

  /// Right upper arm: shoulder → elbow.
  static double _rightUpperWeight(double u, double v) =>
      _capsule(u, v, 0.595, 0.355, 0.610, 0.460, 0.058, 0.055);

  /// Right forearm + hand (mostly covered by the hanging sleeve).
  static double _rightForeWeight(double u, double v) {
    var w = _capsule(u, v, 0.610, 0.460, 0.600, 0.560, 0.052, 0.055);
    w = math.max(w, _ellipse(u, v, 0.588, 0.590, 0.055, 0.050, 0.45));
    return w;
  }

  // -------------------------------------------------------------- meshes
  void _computeMesh(double t, double w, double h) {
    final pose = _poseFor(t, w, h);

    final hipX = _hipU * w;
    final hipY = _hipV * h;
    final chestX = _chestU * w;
    final chestY = _chestV * h;
    final neckX = _neckU * w;
    final neckY = _neckV * h;
    final lShX = _lShoulderU * w;
    final lShY = _lShoulderV * h;
    final lElX = _lElbowU * w;
    final lElY = _lElbowV * h;
    final rShX = _rShoulderU * w;
    final rShY = _rShoulderV * h;
    final rElX = _rElbowU * w;
    final rElY = _rElbowV * h;

    final cosHip = math.cos(pose.hipRoll);
    final sinHip = math.sin(pose.hipRoll);
    final cosBody = math.cos(pose.bodyRoll);
    final sinBody = math.sin(pose.bodyRoll);
    final cosChest = math.cos(pose.chestRoll);
    final sinChest = math.sin(pose.chestRoll);
    final cosHead = math.cos(pose.headRoll);
    final sinHead = math.sin(pose.headRoll);
    final cosLSh = math.cos(pose.lShoulder);
    final sinLSh = math.sin(pose.lShoulder);
    final cosLEl = math.cos(pose.lElbow);
    final sinLEl = math.sin(pose.lElbow);
    final cosRSh = math.cos(pose.rShoulder);
    final sinRSh = math.sin(pose.rShoulder);
    final cosREl = math.cos(pose.rElbow);
    final sinREl = math.sin(pose.rElbow);

    final root = _Affine.local(
      cosA: 1,
      sinA: 0,
      pivotX: hipX,
      pivotY: hipY,
      scaleX: 1,
      tx: pose.hipDx,
      ty: pose.hipDy,
    )
        .compose(_Affine.local(
          cosA: cosBody,
          sinA: sinBody,
          pivotX: hipX,
          pivotY: hipY,
          scaleX: pose.bodyScaleX,
        ))
        .compose(_Affine.local(
          cosA: cosHip,
          sinA: sinHip,
          pivotX: hipX,
          pivotY: hipY,
        ));
    final chest = root.compose(_Affine.local(
      cosA: cosChest,
      sinA: sinChest,
      pivotX: chestX,
      pivotY: chestY,
      scaleX: pose.chestScaleX,
      ty: pose.breathe,
    ));
    final head = chest.compose(_Affine.local(
      cosA: cosHead,
      sinA: sinHead,
      pivotX: neckX,
      pivotY: neckY,
      ty: pose.breathe * 0.4,
    ));
    final armLU = chest.compose(_Affine.local(
      cosA: cosLSh,
      sinA: sinLSh,
      pivotX: lShX,
      pivotY: lShY,
    ));
    final armLF = armLU.compose(_Affine.local(
      cosA: cosLEl,
      sinA: sinLEl,
      pivotX: lElX,
      pivotY: lElY,
      tx: pose.lWristX,
      ty: pose.lWristY,
    ));
    // The floating moon only takes ~45 % of the hand's motion: it drifts with
    // her hand like a held spirit orb instead of being a rigid displaced patch
    // of the painting (which the tracked arm sweeps would otherwise shear).
    final moonBone = root.lerpTo(armLF, 0.45);
    final armRU = chest.compose(_Affine.local(
      cosA: cosRSh,
      sinA: sinRSh,
      pivotX: rShX,
      pivotY: rShY,
    ));
    final armRF = armRU.compose(_Affine.local(
      cosA: cosREl,
      sinA: sinREl,
      pivotX: rElX,
      pivotY: rElY,
      tx: pose.rWristX,
      ty: pose.rWristY,
    ));

    final headTracked = pose.tracked;
    var k = 0;
    for (var j = 0; j <= _rows; j++) {
      final v = j / _rows;
      final vHem = _smooth(_clamp01((v - 0.50) / 0.22));
      final fabricRamp = (0.0012 + 0.0060 * math.pow(v, 1.5).toDouble()) * h;
      for (var i = 0; i <= _cols; i++) {
        final u = i / _cols;
        final x = u * w;
        final y = v * h;

        // ---- weights (head suppresses the others so the crown stays rigid)
        final wHead = _headWeight(u, v);
        final wChest = _region(u, 0.300, 0.700, 0.060) *
            _region(v, 0.240, 0.560, 0.060) *
            (1 - wHead);
        final wPelvis = _region(u, 0.320, 0.680, 0.080) *
            _region(v, 0.400, 0.680, 0.080) *
            (1 - wHead) *
            (1 - wChest * 0.8);

        // Arms: continuous capsule chains along the painted limbs, so tracked
        // shoulder/elbow motion bends the sleeve instead of shearing it.
        final wMoon = _moonWeight(u, v) * (1 - wHead);
        final wArmLU = _leftUpperWeight(u, v) * (1 - wHead);
        final wArmLF =
            _leftForeWeight(u, v) * (1 - wHead) * (1 - wMoon * 0.98);
        final wArmRU = _rightUpperWeight(u, v) * (1 - wHead);
        final wArmRF = _rightForeWeight(u, v) * (1 - wHead);

        // ---- skinning: root transform for every vertex, weighted bone deltas
        final baseX = root.applyX(x, y);
        final baseY = root.applyY(x, y);
        var dx = 0.0;
        var dy = 0.0;
        var wsum = 0.0;

        void addBone(double weight, _Affine bone) {
          if (weight <= 0.002) return;
          dx += weight * (bone.applyX(x, y) - baseX);
          dy += weight * (bone.applyY(x, y) - baseY);
          wsum += weight;
        }

        addBone(wHead, head);
        addBone(wChest, chest);
        addBone(wPelvis, root);
        addBone(wArmLU, armLU);
        addBone(wArmLF, armLF);
        addBone(wArmRU, armRU);
        addBone(wArmRF, armRF);
        addBone(wMoon, moonBone);
        final norm = wsum > 1 ? 1 / wsum : 1;
        dx *= norm;
        dy *= norm;

        // Head "turn" is faked in 2D: the crown swings sideways around the neck.
        if (wHead > 0.002 && pose.headYaw != 0) {
          final lever = ((_neckV - v) / _neckV).clamp(0.0, 1.25);
          dx += wHead * pose.headYaw * lever;
        }

        // ---- skirt: tracked hip swing feeds a travelling hem wave with lag
        if (vHem > 0.001) {
          final amp = pose.skirtAmp * vHem;
          dx += math.sin(pose.skirtPhase - (v - 0.45) * pose.skirtDelay + 0.6) *
              amp *
              w *
              0.020;
          dy += math.cos(pose.skirtPhase * 0.8 - (v - 0.45) * 4.0) *
              amp *
              h *
              0.005;
        }

        // ---- teal ribbons: trailing wave with a delay along their length
        final wRib = _region(u, 0.550, 1.150, 0.100) *
            _region(v, 0.180, 0.980, 0.100);
        if (wRib > 0.001) {
          final amp = pose.ribbonAmp * wRib;
          dx += math.sin(pose.ribbonPhase - u * 7.0 - v * 3.0 + 1.2) *
              amp *
              w *
              0.018;
          dy += math.cos(pose.ribbonPhase * 0.9 - u * 6.0 - v * 2.4) *
              amp *
              h *
              0.009;
        }

        // ---- fine fabric life so the silk never looks frozen between frames
        if (headTracked) {
          dx += (_Noise.value(u * 3.1 + t * 0.055, v * 3.4 - t * 0.040) - 0.5) *
              fabricRamp;
          dy += (_Noise.value(
                    u * 6.2 - t * 0.030 + 4.7,
                    v * 6.5 + t * 0.070 + 1.3,
                  ) -
                  0.5) *
              fabricRamp *
              0.8;
        }

        _positions[k] = baseX + dx;
        _positions[k + 1] = baseY + dy;
        _displacement[k] = baseX + dx - x;
        _displacement[k + 1] = baseY + dy - y;
        k += 2;
      }
    }
  }

  // --------------------------------------------------------------- paint
  @override
  void paint(Canvas canvas, Size size) {
    final image = ChangEArt.image;
    if (image == null) return;
    final l = ChangELayout.of(size);
    if (l.artRect.width < 8 || l.artRect.height < 8) return;
    final t = _sceneSeconds(animation.value);
    final reveal = _figureReveal(t);
    if (reveal <= 0.002) return;

    final shader = _shaderFor(image);
    final cam = ChangECamera.of(l, t);

    canvas.save();
    cam.apply(canvas);
    canvas.translate(l.artRect.left, l.artRect.top);

    final w = l.artRect.width;
    final h = l.artRect.height;
    _computeMesh(t, w, h);

    // The vision materialises out of the moon bloom: halo + painting fade in
    // together. Once revealed there is no extra layer — the supplied RGBA
    // artwork already carries its own feathered edge.
    final fading = reveal < 0.995;
    if (fading) {
      canvas.saveLayer(
        Rect.fromLTRB(-w * 0.7, -h * 0.4, w * 1.7, h * 1.4),
        Paint()..color = Colors.white.withValues(alpha: reveal),
      );
    }
    _paintFigureHalo(canvas, w, h);
    _meshPaint.shader = shader;
    if (_meshUnsupported) {
      _drawStaticFallback(canvas, image, w, h);
    } else {
      try {
        _drawMesh(canvas, _positions, _meshPaint);
      } catch (_) {
        // Defence in depth: a backend that cannot draw vertex meshes must never
        // leave the client with “only moonlight”.
        _meshUnsupported = true;
        _drawStaticFallback(canvas, image, w, h);
      }
    }
    if (fading) canvas.restore();

    _paintShimmer(canvas, l, t, reveal);
    canvas.restore();
  }

  void _drawMesh(Canvas canvas, Float32List positions, Paint paint) {
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: _textureCoordinates,
      indices: _indices,
    );
    // Plain srcOver preserves the painted texture's alpha (the supplied file is
    // already feathered at its borders).
    canvas.drawVertices(vertices, BlendMode.srcOver, paint);
  }

  void _drawStaticFallback(Canvas canvas, ui.Image image, double w, double h) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, w, h),
      _fallbackPaint,
    );
  }

  /// Warm picture-light bleeding past the frame, so the artwork sits inside a
  /// halo of its own palette. This is light (a radial gradient), never a scrim.
  void _paintFigureHalo(Canvas canvas, double w, double h) {
    canvas.save();
    canvas.translate(w * 0.5, h * 0.44);
    canvas.scale(w * 0.5, h * 0.5);
    canvas.drawCircle(Offset.zero, 2.4, _haloWarm);
    canvas.restore();
  }

  /// Gold shimmer: additive twinkles on the painting's brightest pixels
  /// (headdress, embroidery, the little moon), following the rig.
  void _paintShimmer(Canvas canvas, ChangELayout l, double t, double reveal) {
    final sparks = ChangEArt._sparks;
    if (sparks.isEmpty || reveal < 0.25) return;
    final w = l.artRect.width;
    final h = l.artRect.height;
    final flash = _climaxFlash(t);
    final finale = _finaleGlow(t);
    for (final s in sparks) {
      final gx = s.x * _cols;
      final gy = s.y * _rows;
      final dx = _displacementAt(gx, gy, 0);
      final dy = _displacementAt(gx, gy, 1);
      final x = s.x * w + dx;
      final y = s.y * h + dy;
      final twinkle = math
          .pow(
            0.5 +
                0.5 *
                    math.sin(t * (1.2 + s.brightness * 2.6) +
                        s.x * 37.0 +
                        s.y * 23.0),
            3,
          )
          .toDouble();
      final a = reveal *
          (0.10 + 0.85 * twinkle) *
          (0.10 + 0.42 * s.brightness) *
          (1 + 0.6 * flash + 0.4 * finale);
      if (a <= 0.02) continue;
      final radius = (0.45 + s.brightness * 1.05) * l.uiScale;
      _sparkPaint.color = _alpha(_Pal.goldBright, a.clamp(0.0, 0.85));
      canvas.drawCircle(Offset(x, y), radius, _sparkPaint);
      if (s.brightness > 0.72 && twinkle > 0.6) {
        final len = radius * 3.6;
        final flare = Paint()
          ..blendMode = BlendMode.plus
          ..color = _alpha(_Pal.goldBright, a * 0.42)
          ..strokeWidth = radius * 0.42;
        canvas.drawLine(Offset(x - len, y), Offset(x + len, y), flare);
        canvas.drawLine(Offset(x, y - len), Offset(x, y + len), flare);
      }
    }
  }

  double _displacementAt(double gx, double gy, int axis) {
    final i = gx.floor().clamp(0, _cols - 1);
    final j = gy.floor().clamp(0, _rows - 1);
    final fx = (gx - i).clamp(0.0, 1.0);
    final fy = (gy - j).clamp(0.0, 1.0);
    final base = (j * _vCols + i) * 2 + axis;
    final a = _displacement[base];
    final b = _displacement[base + 2];
    final c = _displacement[base + _vCols * 2];
    final d = _displacement[base + _vCols * 2 + 2];
    final top = a + (b - a) * fx;
    final bottom = c + (d - c) * fx;
    return top + (bottom - top) * fy;
  }

  @override
  bool shouldRepaint(covariant ChangEArtPainter oldDelegate) =>
      oldDelegate.animation != animation;
}
