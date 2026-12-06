/// Anatomically proportioned 10-person Highland Ethnic Dance Circle
/// ("Múa Xòe / Xoang Vùng Cao") for the 12s VIP gift.
///
/// Features ZERO stick figures and ZERO `MaskFilter.blur`:
/// - Sculpted tapered human anatomy (filled limbs, contoured torsos, necks,
///   shaded heads, hair, ethnic headdresses, grounded stepping feet).
/// - 10 authentic Vietnamese highland roles spanning adults, elder, women,
///   men, and 2 children (~0.67x scale):
///   0: H'Mông Woman, 1: Highland Girl Child, 2: Khèn Mông Man,
///   3: Thái Múa Xòe Woman, 4: Village Elder (Già Làng),
///   5: Red Dao Woman (Dao Đỏ), 6: Highland Boy Child,
///   7: Tây Nguyên / Mường Brocade Man, 8: Flower H'Mông Woman,
///   9: Highland Festival Drum Man.
/// - Velvety slow-motion cascading Múa Xòe kinematics & directional firelight
///   rim lighting facing the central bonfire.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'vfx_common.dart';

enum HighlandRole {
  womanHmong,
  girlChild,
  manKhen,
  womanThai,
  elder,
  womanDao,
  boyChild,
  manXoang,
  womanHmongFlower,
  manDrum,
}

class HighlandDancerSpec {
  const HighlandDancerSpec({
    required this.role,
    required this.heightScale,
    required this.isWoman,
    required this.isChild,
    required this.hasSkirt,
    required this.primaryCol,
    required this.accentCol,
    required this.trimCol,
    required this.scarfCol,
    required this.holdsBothHands,
  });

  final HighlandRole role;
  final double heightScale;
  final bool isWoman;
  final bool isChild;
  final bool hasSkirt;
  final Color primaryCol;
  final Color accentCol;
  final Color trimCol;
  final Color scarfCol;
  final bool holdsBothHands;
}

const List<HighlandDancerSpec> kHighlandCast = <HighlandDancerSpec>[
  // 0: H'Mông Woman
  HighlandDancerSpec(
    role: HighlandRole.womanHmong,
    heightScale: 0.96,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF212B5C),
    accentCol: Color(0xFFD6323B),
    trimCol: Color(0xFF33C7C2),
    scarfCol: Color(0xFFFF86B8),
    holdsBothHands: true,
  ),
  // 1: Highland Girl Child (~0.67x scale, pom-pom cap & vibrant mini brocade skirt)
  HighlandDancerSpec(
    role: HighlandRole.girlChild,
    heightScale: 0.67,
    isWoman: true,
    isChild: true,
    hasSkirt: true,
    primaryCol: Color(0xFF2C235A),
    accentCol: Color(0xFFE84258),
    trimCol: Color(0xFFFFD056),
    scarfCol: Color(0xFFFFB266),
    holdsBothHands: true,
  ),
  // 2: Highland Man playing Khèn Mông
  HighlandDancerSpec(
    role: HighlandRole.manKhen,
    heightScale: 1.04,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF1D2448),
    accentCol: Color(0xFFCC2C2C),
    trimCol: Color(0xFFFFC854),
    scarfCol: Color(0xFFFFB84D),
    holdsBothHands: false, // Holds curved bamboo Khèn Mông!
  ),
  // 3: Thái Múa Xòe Woman (áo cóm with silver clasps, tằng cẩu + khăn piêu)
  HighlandDancerSpec(
    role: HighlandRole.womanThai,
    heightScale: 0.97,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF1E1A3B),
    accentCol: Color(0xFFC8285C),
    trimCol: Color(0xFF34CCB8),
    scarfCol: Color(0xFFFFD87A),
    holdsBothHands: true,
  ),
  // 4: Village Elder (Già Làng — silver hair bun, ceremonial brocade cloak)
  HighlandDancerSpec(
    role: HighlandRole.elder,
    heightScale: 1.03,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF471A28),
    accentCol: Color(0xFFB8322C),
    trimCol: Color(0xFFFFD468),
    scarfCol: Color(0xFFFFC866),
    holdsBothHands: true,
  ),
  // 5: Red Dao Woman (iconic tall scarlet embroidered headdress & silver beads)
  HighlandDancerSpec(
    role: HighlandRole.womanDao,
    heightScale: 0.96,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF1A2246),
    accentCol: Color(0xFFD92328),
    trimCol: Color(0xFFFFDE82),
    scarfCol: Color(0xFFFF6E6E),
    holdsBothHands: true,
  ),
  // 6: Highland Boy Child (~0.69x scale, embroidered vest & pom-pom cap)
  HighlandDancerSpec(
    role: HighlandRole.boyChild,
    heightScale: 0.69,
    isWoman: false,
    isChild: true,
    hasSkirt: false,
    primaryCol: Color(0xFF202A54),
    accentCol: Color(0xFFD93632),
    trimCol: Color(0xFF42CFC0),
    scarfCol: Color(0xFFFFC45E),
    holdsBothHands: true,
  ),
  // 7: Highland Brocade Man (Tây Nguyên / Mường woven tunic)
  HighlandDancerSpec(
    role: HighlandRole.manXoang,
    heightScale: 1.04,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF241A36),
    accentCol: Color(0xFFC92B2B),
    trimCol: Color(0xFFFFCA52),
    scarfCol: Color(0xFFFFAE52),
    holdsBothHands: true,
  ),
  // 8: Flower H'Mông Woman (vivid multi-band pleated swirling brocade skirt)
  HighlandDancerSpec(
    role: HighlandRole.womanHmongFlower,
    heightScale: 0.95,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF262658),
    accentCol: Color(0xFFE33A48),
    trimCol: Color(0xFF2FD4C4),
    scarfCol: Color(0xFFFF90CC),
    holdsBothHands: true,
  ),
  // 9: Highland Man with small festive slung hand-drum
  HighlandDancerSpec(
    role: HighlandRole.manDrum,
    heightScale: 1.02,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF1E284E),
    accentCol: Color(0xFFD1342C),
    trimCol: Color(0xFFFFD05C),
    scarfCol: Color(0xFFFFBC5E),
    holdsBothHands: true,
  ),
];

class DancerPose {
  const DancerPose({
    required this.index,
    required this.spec,
    required this.angle,
    required this.depth,
    required this.base,
    required this.k,
    required this.hip,
    required this.shoulder,
    required this.head,
    required this.leftHand,
    required this.rightHand,
    required this.beat,
    required this.lag1,
    required this.lag2,
    required this.tangentX,
  });

  final int index;
  final HighlandDancerSpec spec;
  final double angle;
  final double depth;
  final Offset base;
  final double k;
  final Offset hip;
  final Offset shoulder;
  final Offset head;
  final Offset leftHand;
  final Offset rightHand;
  final double beat;
  final double lag1;
  final double lag2;
  final double tangentX;
}

const double _tau = math.pi * 2;
const Color _fireRim = Color(0xFFFFA83E);
const Color _fireHot = Color(0xFFFFE598);
const Color _skinLit = Color(0xFFF0BE96);
const Color _skinShadow = Color(0xFF9E664E);
const Color _silver = Color(0xFFF2F6FF);
const Color _gold = Color(0xFFFFD56B);
const Color _hairDark = Color(0xFF17101E);
const Color _hairSilver = Color(0xFFE8EAF2);

/// Computes silky slow-motion Múa Xòe poses for all 10 dancers around the fire.
List<DancerPose> computeHighlandCirclePoses({
  required Offset danceCenter,
  required double rx,
  required double ry,
  required double sc,
  required double sec,
}) {
  const count = 10;
  // Stately, dreamy slow-motion orbital rotation (aligned so at sec=4.5s all 10
  // dancers frame symmetrically around the bonfire without crowding center).
  final rot = -0.14 + sec * 0.30;
  final angles = List<double>.generate(count, (i) => rot + i * _tau / count);
  final bases = List<Offset>.generate(
    count,
    (i) => Offset(
      danceCenter.dx + math.cos(angles[i]) * rx,
      danceCenter.dy + math.sin(angles[i]) * ry,
    ),
  );

  // First pass: anchor torso & head with smooth eased slow-motion bounce/sway
  final ks = List<double>.filled(count, 1.0);
  final hips = List<Offset>.filled(count, Offset.zero);
  final shoulders = List<Offset>.filled(count, Offset.zero);
  final heads = List<Offset>.filled(count, Offset.zero);
  final beats = List<double>.filled(count, 0.0);
  final lag1s = List<double>.filled(count, 0.0);
  final lag2s = List<double>.filled(count, 0.0);

  for (var i = 0; i < count; i++) {
    final spec = kHighlandCast[i];
    final depth = math.sin(angles[i]);
    final depth01 = (depth + 1.0) * 0.5;
    // Perspective depth scaling + character height scale (adults ~1.0, kids ~0.68)
    final k = (0.85 + 0.24 * depth01) * sc * 1.56 * spec.heightScale;
    ks[i] = k;

    // Silky slow-motion Múa Xòe wave (0.52 Hz rhythmic breathing + cascading phase)
    final beat = sec * _tau * 0.52 + i * (_tau / count);
    beats[i] = beat;
    lag1s[i] = math.sin(beat - 0.58);
    lag2s[i] = math.sin(beat - 1.18);

    // Children skip slightly livelier, adults sway with smooth stately grace
    final hopAmp = spec.isChild ? 3.0 : 2.1;
    final hop = (0.5 - 0.5 * math.cos(beat * 2.0)) * hopAmp * k;
    final sway = math.sin(beat) * (spec.isChild ? 2.2 : 1.9) * k;

    final legH = spec.isChild ? 14.5 * k : 17.8 * k;
    final torsoH = spec.isChild ? 13.0 * k : 15.2 * k;
    // Natural anatomical neck-to-head spacing (zero giraffe necks!)
    final neckHeadH = spec.isChild ? 5.6 * k : 5.4 * k;

    final hip = Offset(bases[i].dx + sway * 0.45, bases[i].dy - hop - legH);
    final shoulder = Offset(bases[i].dx + sway, hip.dy - torsoH);
    final head = Offset(shoulder.dx + sway * 0.16, shoulder.dy - neckHeadH);

    hips[i] = hip;
    shoulders[i] = shoulder;
    heads[i] = head;
  }

  // Second pass: compute true joined clasped-hand positions between adjacent dancers
  // with comfortable natural arm reach and soft travelling Múa Xòe wave!
  final leftHands = List<Offset>.filled(count, Offset.zero);
  final rightHands = List<Offset>.filled(count, Offset.zero);

  for (var i = 0; i < count; i++) {
    final next = (i + 1) % count;
    final specA = kHighlandCast[i];
    final specB = kHighlandCast[next];
    final sA = shoulders[i];
    final sB = shoulders[next];
    final avgK = 0.5 * (ks[i] + ks[next]);
    // Slow travelling wave lifting & lowering joined hands around the circle
    final waveY = math.sin(sec * 1.95 - i * (_tau / count) * 1.5) * 4.4 * avgK;
    final mid = Offset.lerp(sA, sB, 0.5)!;
    final clasp = Offset(mid.dx, mid.dy + 3.8 * avgK - waveY);

    if (specA.holdsBothHands && specB.holdsBothHands) {
      rightHands[i] = clasp;
      leftHands[next] = clasp;
    } else {
      // Next to the Khèn Mông player: neighbor raises a graceful open scarf-hand
      final dirA = (sB.dx >= sA.dx) ? 1.0 : -1.0;
      if (specA.holdsBothHands) {
        rightHands[i] = Offset(sA.dx + dirA * 10.2 * ks[i], sA.dy - 1.8 * ks[i] - waveY * 0.6);
      } else {
        rightHands[i] = Offset(sA.dx + 4.2 * ks[i], sA.dy - 0.8 * ks[i]);
      }
      if (specB.holdsBothHands) {
        leftHands[next] = Offset(sB.dx - dirA * 10.2 * ks[next], sB.dy - 1.8 * ks[next] - waveY * 0.6);
      } else {
        leftHands[next] = Offset(sB.dx - 3.6 * ks[next], sB.dy - 0.8 * ks[next]);
      }
    }
  }

  return List<DancerPose>.generate(count, (i) {
    return DancerPose(
      index: i,
      spec: kHighlandCast[i],
      angle: angles[i],
      depth: math.sin(angles[i]),
      base: bases[i],
      k: ks[i],
      hip: hips[i],
      shoulder: shoulders[i],
      head: heads[i],
      leftHand: leftHands[i],
      rightHand: rightHands[i],
      beat: beats[i],
      lag1: lag1s[i],
      lag2: lag2s[i],
      tangentX: -math.sin(angles[i]),
    );
  });
}

/// Builds a filled, anatomically tapered 2-segment limb path (shoulder -> elbow
/// -> wrist or hip -> knee -> ankle) so limbs look genuinely human, NEVER sticks.
Path _taperedLimbPath(
  Offset a,
  Offset mid,
  Offset b,
  double rA,
  double rMid,
  double rB,
) {
  Offset perp(Offset u, Offset v) {
    final dx = v.dx - u.dx;
    final dy = v.dy - u.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1e-4) return const Offset(1, 0);
    return Offset(-dy / len, dx / len);
  }

  final n1 = perp(a, mid);
  final n2 = perp(mid, b);
  final nM = Offset(n1.dx + n2.dx, n1.dy + n2.dy);
  final mLen = math.sqrt(nM.dx * nM.dx + nM.dy * nM.dy);
  final nm = mLen < 1e-4 ? n1 : Offset(nM.dx / mLen, nM.dy / mLen);

  final aL = a + n1 * rA;
  final aR = a - n1 * rA;
  final mL = mid + nm * rMid;
  final mR = mid - nm * rMid;
  final bL = b + n2 * rB;
  final bR = b - n2 * rB;

  return Path()
    ..moveTo(aL.dx, aL.dy)
    ..quadraticBezierTo(mL.dx, mL.dy, bL.dx, bL.dy)
    ..lineTo(bR.dx, bR.dy)
    ..quadraticBezierTo(mR.dx, mR.dy, aR.dx, aR.dy)
    ..close();
}

/// Paints a soft luminous Múa Xòe scarf/ribbon linking two dancers' clasped hands.
void paintDancerHandLink(
  Canvas c,
  DancerPose a,
  DancerPose b,
  double sc,
  double sec,
  double sceneAlpha,
) {
  if (!a.spec.holdsBothHands || !b.spec.holdsBothHands) return;
  final clasp = a.rightHand;
  final alpha = (0.36 + 0.24 * ((0.5 * (a.depth + b.depth) + 1.0) * 0.5)) * sceneAlpha;
  if (alpha <= 0.01) return;

  // Delicate silk dance scarf draping gracefully down from clasped hands
  final sway = math.sin(sec * 2.6 + a.index * 1.1) * 5.0 * sc;
  final drop = (12.0 + 3.0 * math.cos(sec * 2.1 + a.index)) * sc;
  final scarf = Path()
    ..moveTo(clasp.dx, clasp.dy)
    ..cubicTo(
      clasp.dx + sway * 0.6,
      clasp.dy + drop * 0.45,
      clasp.dx - sway * 0.4,
      clasp.dy + drop * 0.85,
      clasp.dx + sway * 0.85,
      clasp.dy + drop,
    );
  c.drawPath(
    scarf,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.0 * sc
      ..color = withA(a.spec.scarfCol, alpha * 0.78),
  );
  c.drawPath(
    scarf,
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.85 * sc
      ..color = withA(_fireHot, alpha * 0.65),
  );
}

/// Paints one fully sculpted, richly costumed Highland Ethnic Dancer.
void paintHighlandDancer(
  Canvas c, {
  required DancerPose pose,
  required Offset fire,
  required double sc,
  required double sec,
  required double firePulse,
  required double sceneAlpha,
}) {
  if (sceneAlpha <= 0.01) return;
  final spec = pose.spec;
  final k = pose.k;
  final depth01 = (pose.depth + 1.0) * 0.5;
  final facingViewer = pose.depth < 0.08; // back-arc dancers face the fire & viewer!
  final dirToFire = ((fire.dx - pose.base.dx) / (95.0 * sc)).clamp(-1.0, 1.0);
  final fireRimAlpha = (0.48 + 0.42 * depth01) * firePulse * sceneAlpha;
  final rimShift = Offset(dirToFire * 1.35 * k, -0.35 * k);
  final trailDir = -pose.tangentX;

  // 1. Grounded contact shadow on the festival courtyard
  c.drawOval(
    Rect.fromCenter(
      center: pose.base.translate(0, 1.8 * k),
      width: (spec.hasSkirt ? 21.0 : 16.5) * k,
      height: 5.0 * k,
    ),
    pooledPaint()..color = withA(const Color(0xFF07030D), 0.48 * sceneAlpha),
  );

  // 2. Trailing translucent silk Múa Xòe dance scarf behind women & girl
  if (spec.isWoman) {
    final scarfPath = Path()
      ..moveTo(pose.shoulder.dx, pose.shoulder.dy + 2.0 * k)
      ..cubicTo(
        pose.shoulder.dx + trailDir * 8.5 * k + pose.lag1 * 3.0 * k,
        pose.shoulder.dy - 1.5 * k,
        pose.shoulder.dx + trailDir * 15.5 * k + pose.lag2 * 4.5 * k,
        pose.shoulder.dy + 4.5 * k,
        pose.shoulder.dx + trailDir * 21.5 * k + pose.lag2 * 5.8 * k,
        pose.shoulder.dy + 1.0 * k - pose.lag1 * 2.5 * k,
      );
    c.drawPath(
      scarfPath,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.2 * k
        ..color = withA(spec.scarfCol, 0.36 * sceneAlpha),
    );
    c.drawPath(
      scarfPath,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2 * k
        ..color = withA(_fireHot, 0.42 * sceneAlpha),
    );
  }

  // 3. Anatomically Sculpted Stepping Legs & Footwear (filled tapered contours!)
  final stepL = math.sin(pose.beat);
  final stepR = -stepL;
  final liftL = math.max(0.0, math.cos(pose.beat)) * 2.6 * k;
  final liftR = math.max(0.0, -math.cos(pose.beat)) * 2.6 * k;

  final hipL = pose.hip.translate(-2.4 * k, 0);
  final hipR = pose.hip.translate(2.4 * k, 0);
  final footL = Offset(pose.base.dx - 3.4 * k + stepL * 3.6 * k, pose.base.dy - liftL);
  final footR = Offset(pose.base.dx + 3.4 * k + stepR * 3.6 * k, pose.base.dy - liftR);
  final kneeL = Offset.lerp(hipL, footL, 0.50)!.translate(pose.tangentX * 1.4 * k, -liftL * 0.38);
  final kneeR = Offset.lerp(hipR, footR, 0.50)!.translate(pose.tangentX * 1.4 * k, -liftR * 0.38);

  final legTopR = spec.hasSkirt ? 2.1 * k : 2.75 * k;
  final legMidR = spec.hasSkirt ? 1.65 * k : 2.15 * k;
  final legBotR = spec.hasSkirt ? 1.15 * k : 1.55 * k;

  final legCol = spec.hasSkirt
      ? Color.lerp(const Color(0xFF282038), const Color(0xFF423244), depth01)! // woven xà cạp leg wraps
      : Color.lerp(const Color(0xFF1A1D36), const Color(0xFF101326), depth01)!; // indigo tailored trousers

  for (final leg in [
    (hipL, kneeL, footL),
    (hipR, kneeR, footR),
  ]) {
    final path = _taperedLimbPath(leg.$1, leg.$2, leg.$3, legTopR, legMidR, legBotR);
    c.drawPath(
      path.shift(rimShift * 0.7),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..color = withA(_fireRim, fireRimAlpha * 0.45),
    );
    c.drawPath(path, pooledPaint()..color = withA(legCol, sceneAlpha));
    // Crisp flush woven ankle cuff bar (zero protruding circular bead!)
    final ankle = Offset.lerp(leg.$2, leg.$3, 0.84)!;
    c.drawLine(
      ankle.translate(-legBotR * 1.05, 0),
      ankle.translate(legBotR * 1.05, 0),
      pooledPaint()
        ..strokeWidth = 1.2 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.trimCol, 0.88 * sceneAlpha),
    );
    // Sculpted traditional cloth slipper / foot
    c.drawOval(
      Rect.fromCenter(center: leg.$3.translate(pose.tangentX * 1.1 * k, 0.4 * k), width: 4.0 * k, height: 2.0 * k),
      pooledPaint()..color = withA(const Color(0xFF140E1A), sceneAlpha),
    );
  }

  // 4. Sculpted Sleeved Arms with NATURAL screen-side attachment (ZERO chest crossing!)
  final shW = spec.isWoman ? 4.3 * k : 5.3 * k;
  final shL = pose.shoulder.translate(-shW, 1.8 * k);
  final shR = pose.shoulder.translate(shW, 1.8 * k);

  // Assign whichever hand is screen-left to shL, and screen-right to shR
  final screenLeftHand = pose.leftHand.dx <= pose.rightHand.dx ? pose.leftHand : pose.rightHand;
  final screenRightHand = pose.leftHand.dx <= pose.rightHand.dx ? pose.rightHand : pose.leftHand;

  final sleeveCol = Color.lerp(spec.primaryCol, spec.accentCol, spec.role == HighlandRole.womanThai ? 0.85 : 0.15)!;
  final sleeveRimCol = withA(_fireRim, fireRimAlpha * 0.60);

  void drawArm(Offset sh, Offset hand) {
    final vec = hand - sh;
    final dist = vec.distance;
    // Soft graceful anatomical elbow dip (bends smoothly like real Múa Xòe arms!)
    final bendDrop = (5.4 * k - (dist / (22.0 * k)).clamp(0.0, 1.0) * 1.8 * k).clamp(2.6 * k, 6.2 * k);
    final el = Offset.lerp(sh, hand, 0.48)!.translate(0, bendDrop);

    final armPath = _taperedLimbPath(sh, el, hand, 2.25 * k, 1.65 * k, 1.18 * k);
    c.drawPath(
      armPath.shift(rimShift * 0.80),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..color = sleeveRimCol,
    );
    c.drawPath(armPath, pooledPaint()..color = withA(sleeveCol, sceneAlpha));

    // Flush embroidered highland sleeve wrist-cuff stripe (perpendicular to forearm!)
    final fVec = hand - el;
    final fLen = fVec.distance;
    if (fLen > 0.5) {
      final perp = Offset(-fVec.dy / fLen, fVec.dx / fLen);
      final cuff = Offset.lerp(el, hand, 0.80)!;
      c.drawLine(
        cuff - perp * (1.28 * k),
        cuff + perp * (1.28 * k),
        pooledPaint()
          ..strokeWidth = 1.45 * k
          ..strokeCap = StrokeCap.round
          ..color = withA(spec.trimCol, 0.92 * sceneAlpha),
      );
      final midBand = Offset.lerp(el, hand, 0.62)!;
      c.drawLine(
        midBand - perp * (1.38 * k),
        midBand + perp * (1.38 * k),
        pooledPaint()
          ..strokeWidth = 1.25 * k
          ..strokeCap = StrokeCap.round
          ..color = withA(spec.accentCol, 0.88 * sceneAlpha),
      );
    }

    // Sculpted warm-skinned hand
    c.drawCircle(
      hand,
      1.55 * k,
      pooledPaint()..color = withA(Color.lerp(_skinShadow, _skinLit, facingViewer ? 0.82 : 0.45)!, sceneAlpha),
    );
  }

  drawArm(shL, screenLeftHand);
  drawArm(shR, screenRightHand);

  // 5. Contoured Torso & Authentic Ethnic Highland Garments
  if (spec.hasSkirt) {
    _paintWomanOrGirlOutfit(
      c,
      pose: pose,
      spec: spec,
      shW: shW,
      k: k,
      facingViewer: facingViewer,
      rimShift: rimShift,
      fireRimAlpha: fireRimAlpha,
      trailDir: trailDir,
      sceneAlpha: sceneAlpha,
    );
  } else {
    _paintManBoyOrElderOutfit(
      c,
      pose: pose,
      spec: spec,
      shW: shW,
      k: k,
      facingViewer: facingViewer,
      rimShift: rimShift,
      fireRimAlpha: fireRimAlpha,
      trailDir: trailDir,
      sceneAlpha: sceneAlpha,
    );
  }

  // 6. Neck, Silver Neck Torque (Vòng Cổ Bạc), Shaded Head & Authentic Ethnic Headdress
  _paintHeadAndHeaddress(
    c,
    pose: pose,
    spec: spec,
    k: k,
    facingViewer: facingViewer,
    dirToFire: dirToFire,
    rimShift: rimShift,
    fireRimAlpha: fireRimAlpha,
    trailDir: trailDir,
    sceneAlpha: sceneAlpha,
  );

  // 7. Cultural Musical Instruments (Khèn Mông for #2, Festive Drum for #9)
  if (spec.role == HighlandRole.manKhen) {
    _paintKhenMong(c, pose, k, sec, sceneAlpha);
  } else if (spec.role == HighlandRole.manDrum) {
    _paintSlungDrum(c, pose, k, sceneAlpha);
  }
}

void _paintWomanOrGirlOutfit(
  Canvas c, {
  required DancerPose pose,
  required HighlandDancerSpec spec,
  required double shW,
  required double k,
  required bool facingViewer,
  required Offset rimShift,
  required double fireRimAlpha,
  required double trailDir,
  required double sceneAlpha,
}) {
  final sh = pose.shoulder;
  final waist = Offset.lerp(sh, pose.hip, 0.72)!;
  final waistW = shW * 0.78;
  final isThai = spec.role == HighlandRole.womanThai;

  // A. Pleated Swirling Brocade Skirt (Váy Xòe Thổ Cẩm / Váy Thái)
  final baseFlare = isThai ? 10.5 : (spec.isChild ? 12.2 : 14.2);
  final flare = (baseFlare + 1.8 * (0.5 + 0.5 * math.sin(pose.beat * 2.0))) * k;
  final skirtSway = (pose.lag1 * 3.0 + trailDir * 2.8) * k;
  final skirtLen = isThai ? 16.5 * k : (spec.isChild ? 10.5 * k : 13.8 * k);
  final hemY = waist.dy + skirtLen;

  // Build organic pleated skirt with gently undulating 4-pleat scalloped hem
  final skirt = Path()
    ..moveTo(waist.dx - waistW, waist.dy)
    ..cubicTo(
      waist.dx - flare * 0.70 + skirtSway * 0.4,
      waist.dy + skirtLen * 0.45,
      waist.dx - flare * 1.02 + skirtSway * 0.85,
      hemY - 1.5 * k,
      waist.dx - flare + skirtSway,
      hemY - 0.6 * k,
    );
  const pleats = 4;
  for (var p = 0; p < pleats; p++) {
    final u0 = p / pleats;
    final u1 = (p + 1) / pleats;
    final um = (u0 + u1) * 0.5;
    final xM = lerp(waist.dx - flare + skirtSway, waist.dx + flare + skirtSway, um);
    final x1 = lerp(waist.dx - flare + skirtSway, waist.dx + flare + skirtSway, u1);
    final waveDip = (1.9 + 0.9 * math.sin(pose.beat * 2.0 + p * 1.5)) * k;
    final arch = math.sin(um * math.pi) * 2.2 * k;
    skirt.quadraticBezierTo(xM, hemY + waveDip + arch, x1, hemY + arch * 0.65 - 0.4 * k);
  }
  skirt
    ..cubicTo(
      waist.dx + flare * 1.02 + skirtSway * 0.85,
      hemY - 1.5 * k,
      waist.dx + flare * 0.70 + skirtSway * 0.4,
      waist.dy + skirtLen * 0.45,
      waist.dx + waistW,
      waist.dy,
    )
    ..close();

  // Warm firelight rim behind swirling skirt
  c.drawPath(
    skirt.shift(rimShift),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireRim, fireRimAlpha * 0.65),
  );

  // Rich shaded brocade skirt fill
  final skirtTopCol = Color.lerp(spec.primaryCol, const Color(0xFF141126), facingViewer ? 0.05 : 0.25)!;
  final skirtMidCol = Color.lerp(spec.primaryCol, spec.accentCol, isThai ? 0.16 : 0.42)!;
  c.drawPath(
    skirt,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        waist,
        Offset(waist.dx + skirtSway, hemY + 2 * k),
        [
          withA(skirtTopCol, sceneAlpha),
          withA(skirtMidCol, sceneAlpha),
          withA(Color.lerp(spec.accentCol, _fireRim, 0.22)!, sceneAlpha),
        ],
        const [0.0, 0.62, 1.0],
      ),
  );

  // Woven geometric brocade stripes (hoa văn thổ cẩm) & vertical pleat folds clipped to skirt!
  c.save();
  c.clipPath(skirt);
  // Subtle vertical pleat crease shadows
  final pleatP = pooledPaint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.85 * k
    ..color = withA(const Color(0xFF0A0614), 0.35 * sceneAlpha);
  for (var f = -2; f <= 2; f++) {
    c.drawLine(
      Offset(waist.dx + f * waistW * 0.42, waist.dy),
      Offset(waist.dx + skirtSway + f * flare * 0.42, hemY + 2 * k),
      pleatP,
    );
  }
  // Curved woven brocade horizontal bands near lower skirt
  void drawBrocadeBand(double fracY, double thickness, Color col) {
    final by = waist.dy + skirtLen * fracY;
    final bw = lerp(waistW, flare * 1.05, fracY);
    final sx = skirtSway * fracY;
    final band = Path()
      ..moveTo(waist.dx - bw + sx, by)
      ..quadraticBezierTo(waist.dx + sx, by + 2.4 * k, waist.dx + bw + sx, by);
    c.drawPath(
      band,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..color = withA(col, 0.92 * sceneAlpha),
    );
  }

  drawBrocadeBand(0.68, 2.4 * k, spec.accentCol);
  drawBrocadeBand(0.81, 1.65 * k, spec.trimCol);
  drawBrocadeBand(0.91, 1.25 * k, _gold);
  c.restore();

  // Golden firelit shimmer along the swirling skirt hem
  c.drawPath(
    Path()
      ..moveTo(waist.dx - flare + skirtSway, hemY - 0.5 * k)
      ..quadraticBezierTo(waist.dx + skirtSway, hemY + 3.2 * k, waist.dx + flare + skirtSway, hemY - 0.5 * k),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.05 * k
      ..color = withA(_fireHot, 0.72 * fireRimAlpha),
  );

  // B. Contoured Fitted Highland Bodice with natural sloped shoulders & waist curve
  final bodice = Path()
    ..moveTo(sh.dx - 1.9 * k, sh.dy - 0.5 * k)
    ..quadraticBezierTo(sh.dx - shW * 0.75, sh.dy - 0.1 * k, sh.dx - shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(sh.dx - shW * 0.85, (sh.dy + waist.dy) * 0.55, waist.dx - waistW, waist.dy + 1.0 * k)
    ..quadraticBezierTo(waist.dx, waist.dy + 2.1 * k, waist.dx + waistW, waist.dy + 1.0 * k)
    ..quadraticBezierTo(sh.dx + shW * 0.85, (sh.dy + waist.dy) * 0.55, sh.dx + shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(sh.dx + shW * 0.75, sh.dy - 0.1 * k, sh.dx + 1.9 * k, sh.dy - 0.5 * k)
    ..close();

  final bodiceCol = isThai ? spec.accentCol : spec.primaryCol;
  c.drawPath(
    bodice.shift(rimShift * 0.7),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireRim, fireRimAlpha * 0.55),
  );
  c.drawPath(
    bodice,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        sh.translate(-shW, 0),
        sh.translate(shW, 8 * k),
        [
          withA(Color.lerp(bodiceCol, const Color(0xFF140E22), 0.18)!, sceneAlpha),
          withA(bodiceCol, sceneAlpha),
          withA(Color.lerp(bodiceCol, _fireRim, 0.25)!, sceneAlpha),
        ],
        const [0.0, 0.55, 1.0],
      ),
  );

  // Ethnic collar trim & silver buttons (hàng cúc bạc áo cóm / viền cổ Dao Đỏ)
  if (facingViewer) {
    final lapel = Path()
      ..moveTo(sh.dx - 2.3 * k, sh.dy + 0.8 * k)
      ..lineTo(sh.dx, sh.dy + 5.8 * k)
      ..lineTo(sh.dx + 2.3 * k, sh.dy + 0.8 * k);
    c.drawPath(
      lapel,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (spec.role == HighlandRole.womanDao ? 2.1 : 1.3) * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.role == HighlandRole.womanDao ? const Color(0xFFE82B2B) : spec.trimCol, 0.95 * sceneAlpha),
    );
    // Gleaming vertical row of tiny silver butterfly clasps down the front!
    for (var b = 0; b < 4; b++) {
      final by = lerp(sh.dy + 3.2 * k, waist.dy - 0.8 * k, b / 3.0);
      c.drawCircle(Offset(sh.dx, by), 0.72 * k, pooledPaint()..color = withA(_silver, 0.92 * sceneAlpha));
    }
  } else {
    // Embroidered square back yoke panel (cổ áo thổ cẩm sau lưng!)
    c.drawRect(
      Rect.fromCenter(center: sh.translate(0, 3.8 * k), width: shW * 1.15, height: 3.6 * k),
      pooledPaint()..color = withA(spec.accentCol, 0.88 * sceneAlpha),
    );
    c.drawRect(
      Rect.fromCenter(center: sh.translate(0, 3.8 * k), width: shW * 0.75, height: 1.5 * k),
      pooledPaint()..color = withA(_gold, 0.90 * sceneAlpha),
    );
  }

  // C. Colorful Cinched Woven Waist Sash (Thắt Lưng Thổ Cẩm) + trailing sash ties
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: waist.translate(0, 0.5 * k), width: waistW * 2.15, height: 2.6 * k),
      Radius.circular(1.2 * k),
    ),
    pooledPaint()..color = withA(isThai ? spec.trimCol : spec.accentCol, 0.96 * sceneAlpha),
  );
  // Trailing woven sash ends fluttering slightly behind waist
  final sashEnd = Path()
    ..moveTo(waist.dx + trailDir * waistW * 0.65, waist.dy + 1.2 * k)
    ..quadraticBezierTo(
      waist.dx + trailDir * (waistW + 3.2 * k) + pose.lag1 * 1.5 * k,
      waist.dy + 5.8 * k,
      waist.dx + trailDir * (waistW + 4.8 * k) + pose.lag2 * 2.4 * k,
      waist.dy + 9.8 * k,
    );
  c.drawPath(
    sashEnd,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65 * k
      ..strokeCap = StrokeCap.round
      ..color = withA(spec.trimCol, 0.88 * sceneAlpha),
  );
}

void _paintManBoyOrElderOutfit(
  Canvas c, {
  required DancerPose pose,
  required HighlandDancerSpec spec,
  required double shW,
  required double k,
  required bool facingViewer,
  required Offset rimShift,
  required double fireRimAlpha,
  required double trailDir,
  required double sceneAlpha,
}) {
  final sh = pose.shoulder;
  final hip = pose.hip;
  final sway = (pose.lag1 * 1.6 + trailDir * 1.5) * k;
  final hemY = hip.dy + (spec.role == HighlandRole.elder ? 6.8 : 4.2) * k;
  final hemW = shW * (spec.role == HighlandRole.elder ? 1.18 : 1.02);

  // Tailored Ethnic Tunic / Indigo Jacket with natural sloped shoulders & athletic taper
  final waist = Offset.lerp(sh, hip, 0.72)!;
  final waistW = shW * 0.82;
  final tunic = Path()
    ..moveTo(sh.dx - 2.2 * k, sh.dy - 0.6 * k)
    ..quadraticBezierTo(sh.dx - shW * 0.78, sh.dy - 0.1 * k, sh.dx - shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(waist.dx - waistW, waist.dy, hip.dx - hemW + sway, hemY)
    ..quadraticBezierTo(hip.dx + sway, hemY + 2.0 * k, hip.dx + hemW + sway, hemY)
    ..quadraticBezierTo(waist.dx + waistW, waist.dy, sh.dx + shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(sh.dx + shW * 0.78, sh.dy - 0.1 * k, sh.dx + 2.2 * k, sh.dy - 0.6 * k)
    ..close();

  c.drawPath(
    tunic.shift(rimShift * 0.85),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireRim, fireRimAlpha * 0.62),
  );
  c.drawPath(
    tunic,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        sh.translate(-shW, 0),
        hip.translate(hemW, 5 * k),
        [
          withA(Color.lerp(spec.primaryCol, const Color(0xFF0E0B1A), 0.22)!, sceneAlpha),
          withA(spec.primaryCol, sceneAlpha),
          withA(Color.lerp(spec.primaryCol, _fireRim, 0.22)!, sceneAlpha),
        ],
        const [0.0, 0.55, 1.0],
      ),
  );

  // Ceremonial Brocade Shoulder Mantle for the Village Elder (Già Làng)
  if (spec.role == HighlandRole.elder) {
    final mantle = Path()
      ..moveTo(sh.dx - shW * 1.12, sh.dy + 0.8 * k)
      ..lineTo(sh.dx + shW * 1.12, sh.dy + 0.8 * k)
      ..lineTo(sh.dx + shW * 1.05 + sway * 0.6, sh.dy + 9.2 * k)
      ..quadraticBezierTo(sh.dx + sway * 0.5, sh.dy + 11.2 * k, sh.dx - shW * 1.05 + sway * 0.6, sh.dy + 9.2 * k)
      ..close();
    c.drawPath(mantle, pooledPaint()..color = withA(const Color(0xFF7D1C24), 0.96 * sceneAlpha));
    c.drawPath(
      Path()
        ..moveTo(sh.dx - shW * 1.05 + sway * 0.6, sh.dy + 9.0 * k)
        ..quadraticBezierTo(sh.dx + sway * 0.5, sh.dy + 11.0 * k, sh.dx + shW * 1.05 + sway * 0.6, sh.dy + 9.0 * k),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * k
        ..color = withA(_gold, 0.95 * sceneAlpha),
    );
  }

  // Embroidered chest placket / geometric brocade hem & diagonal sash
  c.drawLine(
    Offset(hip.dx - hemW * 0.94 + sway, hemY - 1.5 * k),
    Offset(hip.dx + hemW * 0.94 + sway, hemY - 1.5 * k),
    pooledPaint()
      ..strokeWidth = 1.8 * k
      ..color = withA(spec.accentCol, 0.95 * sceneAlpha),
  );
  c.drawLine(
    Offset(hip.dx - hemW * 0.92 + sway, hemY - 0.3 * k),
    Offset(hip.dx + hemW * 0.92 + sway, hemY - 0.3 * k),
    pooledPaint()
      ..strokeWidth = 0.9 * k
      ..color = withA(spec.trimCol, 0.95 * sceneAlpha),
  );

  // Diagonal highland woven chest band (for Man Xoang & Boy Child) or open embroidered placket
  if (spec.role == HighlandRole.manXoang || spec.role == HighlandRole.boyChild) {
    c.drawLine(
      Offset(sh.dx - shW * 0.65, sh.dy + 1.2 * k),
      Offset(hip.dx + hemW * 0.62, hip.dy - 1.0 * k),
      pooledPaint()
        ..strokeWidth = 2.0 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.accentCol, 0.92 * sceneAlpha),
    );
    c.drawLine(
      Offset(sh.dx - shW * 0.65, sh.dy + 1.2 * k),
      Offset(hip.dx + hemW * 0.62, hip.dy - 1.0 * k),
      pooledPaint()
        ..strokeWidth = 0.75 * k
        ..color = withA(_gold, 0.90 * sceneAlpha),
    );
  } else if (facingViewer) {
    // Embroidered vertical highland vest opening + silver buttons
    c.drawLine(
      Offset(sh.dx, sh.dy + 1.5 * k),
      Offset(hip.dx, hip.dy + 1.5 * k),
      pooledPaint()
        ..strokeWidth = 1.8 * k
        ..color = withA(spec.accentCol, 0.92 * sceneAlpha),
    );
    for (var b = 0; b < 3; b++) {
      c.drawCircle(
        Offset(sh.dx, lerp(sh.dy + 3.0 * k, hip.dy - 1.5 * k, b / 2.0)),
        0.65 * k,
        pooledPaint()..color = withA(_gold, 0.92 * sceneAlpha),
      );
    }
  }

  // Bright scarlet woven waist sash (đai lưng đỏ)
  final sashPos = Offset.lerp(sh, hip, 0.78)!;
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: sashPos, width: waistW * 2.12, height: 2.4 * k),
      Radius.circular(1.0 * k),
    ),
    pooledPaint()..color = withA(spec.accentCol, 0.96 * sceneAlpha),
  );
  c.drawLine(
    Offset(sashPos.dx - waistW * 0.92, sashPos.dy),
    Offset(sashPos.dx + waistW * 0.92, sashPos.dy),
    pooledPaint()
      ..strokeWidth = 0.75 * k
      ..color = withA(_gold, 0.90 * sceneAlpha),
  );
}

void _paintHeadAndHeaddress(
  Canvas c, {
  required DancerPose pose,
  required HighlandDancerSpec spec,
  required double k,
  required bool facingViewer,
  required double dirToFire,
  required Offset rimShift,
  required double fireRimAlpha,
  required double trailDir,
  required double sceneAlpha,
}) {
  final head = pose.head;
  final sh = pose.shoulder;
  // Children have slightly larger cute head proportion
  final headR = (spec.isChild ? 4.4 : 3.9) * k;

  // 1. Anatomical warm-skinned neck
  c.drawLine(
    Offset(sh.dx, sh.dy + 1.2 * k),
    Offset(head.dx, head.dy + headR * 0.72),
    pooledPaint()
      ..strokeWidth = (spec.isWoman ? 2.5 : 3.1) * k
      ..strokeCap = StrokeCap.round
      ..color = withA(Color.lerp(_skinShadow, _skinLit, facingViewer ? 0.75 : 0.40)!, sceneAlpha),
  );

  // 2. Gleaming Silver Neck Torque (Vòng Cổ Bạc) on highland women!
  if (spec.isWoman && !spec.isChild) {
    c.drawArc(
      Rect.fromCenter(center: sh.translate(0, 0.5 * k), width: 7.4 * k, height: 4.0 * k),
      0.15,
      math.pi - 0.30,
      false,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(_silver, 0.95 * sceneAlpha),
    );
  }

  // 3. Flowing hair behind head for women facing away or side-profile
  if (spec.isWoman && !spec.isChild && spec.role != HighlandRole.womanThai && spec.role != HighlandRole.womanDao) {
    final braid = Path()
      ..moveTo(head.dx + trailDir * 1.5 * k, head.dy + 1.0 * k)
      ..quadraticBezierTo(
        head.dx + trailDir * 5.2 * k + pose.lag1 * 1.8 * k,
        head.dy + 5.8 * k,
        head.dx + trailDir * 6.8 * k + pose.lag2 * 2.2 * k,
        head.dy + 9.5 * k,
      );
    c.drawPath(
      braid,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(_hairDark, sceneAlpha),
    );
  }

  // 4. Warm firelight halo behind head
  c.drawCircle(
    head + rimShift * 0.85,
    headR * 1.12,
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireHot, fireRimAlpha * 0.62),
  );

  // 5. Sculpted oval human head with directional firelight skin gradient
  final headRect = Rect.fromCenter(center: head, width: headR * 1.88, height: headR * 2.08);
  if (facingViewer) {
    c.drawOval(
      headRect,
      pooledPaint()
        ..shader = ui.Gradient.radial(
          head.translate(dirToFire * headR * 0.35, -headR * 0.15),
          headR * 1.45,
          [
            withA(_skinLit, sceneAlpha),
            withA(const Color(0xFFD69A76), sceneAlpha),
            withA(_skinShadow, sceneAlpha),
          ],
          const [0.0, 0.58, 1.0],
        ),
    );
    // Warm hair crown framing forehead & temples
    c.drawArc(
      headRect.inflate(0.25 * k),
      math.pi * 1.04,
      math.pi * 0.92,
      true,
      pooledPaint()..color = withA(spec.role == HighlandRole.elder ? _hairSilver : _hairDark, sceneAlpha),
    );
    // Delicate rosy firelight warmth on cheeks (zero cartoonish dot eyes — painterly anime/film silhouette!)
    c.drawCircle(
      head.translate(-headR * 0.34, headR * 0.20),
      headR * 0.22,
      pooledPaint()..color = withA(const Color(0xFFE06868), 0.28 * sceneAlpha),
    );
    c.drawCircle(
      head.translate(headR * 0.34, headR * 0.20),
      headR * 0.22,
      pooledPaint()..color = withA(const Color(0xFFE06868), 0.28 * sceneAlpha),
    );
  } else {
    // Front-arc dancer facing inward toward bonfire: show rich sculpted dark hair back + warm ear/cheek rim!
    c.drawOval(
      headRect,
      pooledPaint()..color = withA(Color.lerp(_skinShadow, _skinLit, 0.35)!, sceneAlpha),
    );
    c.drawOval(
      headRect.deflate(0.1 * k),
      pooledPaint()
        ..shader = ui.Gradient.radial(
          head.translate(dirToFire * headR * 0.5, -headR * 0.3),
          headR * 1.5,
          [
            withA(spec.role == HighlandRole.elder ? _hairSilver : const Color(0xFF3A2438), sceneAlpha),
            withA(spec.role == HighlandRole.elder ? const Color(0xFF9EA2B8) : _hairDark, sceneAlpha),
          ],
        ),
    );
  }

  // 6. Authentic Ethnic Headdresses (distinct silhouette per highland group!)
  switch (spec.role) {
    case HighlandRole.womanDao:
      // Iconic tall sculptural Scarlet Red Dao embroidered crown scarf + silver coins + tassels
      final crown = RRect.fromRectAndCorners(
        Rect.fromCenter(center: head.translate(0, -headR * 0.85), width: headR * 2.55, height: headR * 1.55),
        topLeft: Radius.circular(headR * 0.55),
        topRight: Radius.circular(headR * 0.55),
        bottomLeft: Radius.circular(headR * 0.25),
        bottomRight: Radius.circular(headR * 0.25),
      );
      c.drawRRect(crown, pooledPaint()..color = withA(const Color(0xFFD61E26), sceneAlpha));
      // Embroidered gold zigzag / silver coin band across crown
      c.drawLine(
        Offset(head.dx - headR * 1.15, head.dy - headR * 0.82),
        Offset(head.dx + headR * 1.15, head.dy - headR * 0.82),
        pooledPaint()
          ..strokeWidth = 1.2 * k
          ..color = withA(_gold, 0.92 * sceneAlpha),
      );
      for (var s = -2; s <= 2; s++) {
        c.drawCircle(
          Offset(head.dx + s * headR * 0.45, head.dy - headR * 0.38),
          0.62 * k,
          pooledPaint()..color = withA(_silver, 0.95 * sceneAlpha),
        );
      }
      // Side crimson tassels
      c.drawLine(
        Offset(head.dx - headR * 1.15, head.dy - headR * 0.2),
        Offset(head.dx - headR * 1.35 + pose.lag1 * k, head.dy + headR * 0.9),
        pooledPaint()
          ..strokeWidth = 1.3 * k
          ..color = withA(const Color(0xFFFF3B3B), sceneAlpha),
      );
      c.drawLine(
        Offset(head.dx + headR * 1.15, head.dy - headR * 0.2),
        Offset(head.dx + headR * 1.35 + pose.lag1 * k, head.dy + headR * 0.9),
        pooledPaint()
          ..strokeWidth = 1.3 * k
          ..color = withA(const Color(0xFFFF3B3B), sceneAlpha),
      );

    case HighlandRole.womanThai:
      // Iconic Thái high top-bun (Tằng Cẩu) wrapped in embroidered Khăn Piêu!
      c.drawCircle(
        head.translate(0, -headR * 1.15),
        headR * 0.62,
        pooledPaint()..color = withA(_hairDark, sceneAlpha),
      );
      // Embroidered Khăn Piêu band draped cleanly across crown with scarlet/gold edge
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: head.translate(0, -headR * 0.72), width: headR * 2.25, height: headR * 0.65),
          Radius.circular(headR * 0.32),
        ),
        pooledPaint()..color = withA(const Color(0xFF1F1938), sceneAlpha),
      );
      c.drawLine(
        Offset(head.dx - headR * 0.95, head.dy - headR * 0.72),
        Offset(head.dx + headR * 0.95, head.dy - headR * 0.72),
        pooledPaint()
          ..strokeWidth = 1.1 * k
          ..color = withA(const Color(0xFFFF4D73), 0.95 * sceneAlpha),
      );
      // Silver hairpin (trâm bạc) glinting in the top bun
      c.drawLine(
        Offset(head.dx - headR * 0.85, head.dy - headR * 1.25),
        Offset(head.dx + headR * 0.85, head.dy - headR * 1.05),
        pooledPaint()
          ..strokeWidth = 0.85 * k
          ..color = withA(_silver, 0.95 * sceneAlpha),
      );

    case HighlandRole.womanHmong:
    case HighlandRole.womanHmongFlower:
      // Wide layered pleated H'Mông turban (Khăn Vấn Tròn) with vivid woven stripe
      c.drawOval(
        Rect.fromCenter(center: head.translate(0, -headR * 0.74), width: headR * 2.55, height: headR * 1.05),
        pooledPaint()..color = withA(spec.primaryCol, sceneAlpha),
      );
      c.drawArc(
        Rect.fromCenter(center: head.translate(0, -headR * 0.74), width: headR * 2.40, height: headR * 0.82),
        0.1,
        math.pi - 0.2,
        false,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25 * k
          ..color = withA(spec.accentCol, 0.95 * sceneAlpha),
      );
      c.drawCircle(
        head.translate(headR * 1.15, -headR * 0.45),
        1.1 * k,
        pooledPaint()..color = withA(spec.trimCol, 0.95 * sceneAlpha),
      );

    case HighlandRole.girlChild:
    case HighlandRole.boyChild:
      // Adorable embroidered highland children's cap with bouncy crimson & gold pom-poms!
      final cap = Rect.fromCenter(center: head.translate(0, -headR * 0.45), width: headR * 2.15, height: headR * 1.40);
      c.drawArc(cap, math.pi, math.pi, true, pooledPaint()..color = withA(spec.accentCol, sceneAlpha));
      // Embroidered gold headband rim
      c.drawLine(
        Offset(head.dx - headR * 1.02, head.dy - headR * 0.42),
        Offset(head.dx + headR * 1.02, head.dy - headR * 0.42),
        pooledPaint()
          ..strokeWidth = 1.35 * k
          ..strokeCap = StrokeCap.round
          ..color = withA(_gold, 0.96 * sceneAlpha),
      );
      // Bouncy colorful pom-poms!
      final pomBounce = pose.lag1 * 0.8 * k;
      if (spec.role == HighlandRole.girlChild) {
        c.drawCircle(
          head.translate(-headR * 0.85, -headR * 0.95 + pomBounce),
          1.75 * k,
          pooledPaint()..color = withA(const Color(0xFFFF4D6B), sceneAlpha),
        );
        c.drawCircle(
          head.translate(headR * 0.85, -headR * 0.95 - pomBounce),
          1.75 * k,
          pooledPaint()..color = withA(_gold, sceneAlpha),
        );
      } else {
        c.drawCircle(
          head.translate(0, -headR * 1.25 + pomBounce),
          1.85 * k,
          pooledPaint()..color = withA(const Color(0xFFFF4238), sceneAlpha),
        );
      }

    case HighlandRole.elder:
      // Distinguished Village Elder ceremonial dark-crimson & gold wrapped turban + silver hair wisps
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: head.translate(0, -headR * 0.68), width: headR * 2.35, height: headR * 0.95),
          Radius.circular(headR * 0.45),
        ),
        pooledPaint()..color = withA(const Color(0xFF7D1922), sceneAlpha),
      );
      c.drawLine(
        Offset(head.dx - headR * 1.05, head.dy - headR * 0.68),
        Offset(head.dx + headR * 1.05, head.dy - headR * 0.68),
        pooledPaint()
          ..strokeWidth = 1.15 * k
          ..color = withA(_gold, 0.95 * sceneAlpha),
      );
      // Dignified silver beard hint when facing viewer
      if (facingViewer) {
        c.drawArc(
          Rect.fromCenter(center: head.translate(0, headR * 0.55), width: headR * 1.1, height: headR * 0.9),
          0.25,
          math.pi - 0.50,
          false,
          pooledPaint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.45 * k
            ..strokeCap = StrokeCap.round
            ..color = withA(_hairSilver, 0.90 * sceneAlpha),
        );
      }

    case HighlandRole.manKhen:
    case HighlandRole.manXoang:
    case HighlandRole.manDrum:
      // Traditional scarlet / indigo wrapped highland men's headband (Khăn Vấn Nam)
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: head.translate(0, -headR * 0.52), width: headR * 2.15, height: headR * 0.52),
          Radius.circular(headR * 0.25),
        ),
        pooledPaint()..color = withA(spec.accentCol, sceneAlpha),
      );
      c.drawLine(
        Offset(head.dx - headR * 0.95, head.dy - headR * 0.52),
        Offset(head.dx + headR * 0.95, head.dy - headR * 0.52),
        pooledPaint()
          ..strokeWidth = 0.75 * k
          ..color = withA(_gold, 0.88 * sceneAlpha),
      );
  }
}

/// Paints an authentic curved bamboo Khèn Mông (highland mouth organ) held by dancer #2.
void _paintKhenMong(Canvas c, DancerPose pose, double k, double sec, double sceneAlpha) {
  final mouth = pose.head.translate(1.4 * k, 1.6 * k);
  final tilt = -0.22 + math.sin(sec * 2.0) * 0.12;
  final ks = k * 0.72;

  c.save();
  c.translate(mouth.dx, mouth.dy);
  c.rotate(tilt);

  // Curved dark wooden windchest (bầu khèn)
  final chest = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(5.2 * ks, 1.2 * ks, 8.6 * ks, 3.8 * ks)
    ..quadraticBezierTo(4.8 * ks, 5.8 * ks, 0, 1.8 * ks)
    ..close();
  c.drawPath(chest, pooledPaint()..color = withA(const Color(0xFF5A2E1A), sceneAlpha));

  // 6 graduated gracefully curved golden-bamboo pipes fanning upward & downward!
  final pipeP = pooledPaint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.0 * ks
    ..color = withA(const Color(0xFFE8BE68), 0.96 * sceneAlpha);
  for (var p = 0; p < 6; p++) {
    final px = (4.0 + p * 1.1) * ks;
    final topLen = (7.8 + p * 2.1) * ks;
    final botLen = (3.6 + (5 - p) * 0.7) * ks;
    final pipe = Path()
      ..moveTo(px - 0.9 * ks, 3.2 * ks + botLen)
      ..quadraticBezierTo(px + 0.9 * ks, 1.8 * ks, px + (2.2 + p * 0.75) * ks, -topLen);
    c.drawPath(pipe, pipeP);
  }
  c.restore();
}

/// Paints a small slung traditional highland hand-drum at dancer #9's waist.
void _paintSlungDrum(Canvas c, DancerPose pose, double k, double sceneAlpha) {
  final ctr = pose.hip.translate(3.8 * k, -1.5 * k);
  c.save();
  c.translate(ctr.dx, ctr.dy);
  c.rotate(0.28);
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 7.2 * k, height: 5.0 * k),
      Radius.circular(1.8 * k),
    ),
    pooledPaint()..color = withA(const Color(0xFF8C281E), sceneAlpha),
  );
  // Warm parchment drumhead
  c.drawOval(
    Rect.fromCenter(center: Offset(3.1 * k, 0), width: 2.2 * k, height: 4.8 * k),
    pooledPaint()..color = withA(const Color(0xFFF2D69A), sceneAlpha),
  );
  c.restore();
}
