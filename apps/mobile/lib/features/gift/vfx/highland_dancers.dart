/// Studio-Grade 10-Person Highland Ethnic Dance Circle
/// ("Múa Xòe / Xoang Vùng Cao Đêm Hội") for the 12s VIP gift.
///
/// Features ZERO stick figures and ZERO `MaskFilter.blur`:
/// - Natural human proportions with 2-bone analytical Inverse Kinematics (IK)
///   arms so clasped hands NEVER stretch into rubbery limbs.
/// - Warm Studio-Ghibli/painterly expressive faces with crescent laughing eyes,
///   sparkling pupils, open singing smiles, rosy firelit cheeks, hair bangs,
///   ear ornaments, and distinct ethnic headdresses.
/// - Rich woven geometric thổ cẩm diamond/chevron patterns on swirling multi-pleat
///   skirts, embroidered vests, silver butterfly clasps, and fluttering silk scarves.
/// - Joyful living festival choreography: rhythmic knee-bounce stepping, playful
///   hopping children, singing expressions, leaning Khèn Mông performer with
///   floating golden musical notes (`♪ ♫`), rhythmic slung drum beats, and
///   drifting festive laughter sparkles.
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
  // 0: H'Mông Woman (Indigo & scarlet flower brocade)
  HighlandDancerSpec(
    role: HighlandRole.womanHmong,
    heightScale: 0.96,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF23306A),
    accentCol: Color(0xFFE03542),
    trimCol: Color(0xFF39D9CF),
    scarfCol: Color(0xFFFF8EC2),
    holdsBothHands: true,
  ),
  // 1: Highland Girl Child (~0.70x scale, bouncy pom-pom cap & joyful skips)
  HighlandDancerSpec(
    role: HighlandRole.girlChild,
    heightScale: 0.70,
    isWoman: true,
    isChild: true,
    hasSkirt: true,
    primaryCol: Color(0xFF322668),
    accentCol: Color(0xFFF04664),
    trimCol: Color(0xFFFFD85E),
    scarfCol: Color(0xFFFFBC6E),
    holdsBothHands: true,
  ),
  // 2: Highland Man playing curved bamboo Khèn Mông
  HighlandDancerSpec(
    role: HighlandRole.manKhen,
    heightScale: 1.03,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF1E2952),
    accentCol: Color(0xFFD93030),
    trimCol: Color(0xFFFFD258),
    scarfCol: Color(0xFFFFC15A),
    holdsBothHands: false,
  ),
  // 3: Thái Múa Xòe Woman (emerald/magenta áo cóm, silver clasps, tằng cẩu + khăn piêu)
  HighlandDancerSpec(
    role: HighlandRole.womanThai,
    heightScale: 0.97,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF221D44),
    accentCol: Color(0xFFD82E6A),
    trimCol: Color(0xFF3ADAC4),
    scarfCol: Color(0xFFFFE288),
    holdsBothHands: true,
  ),
  // 4: Village Elder (Già Làng — silver hair & beard, crimson-gold ceremonial mantle)
  HighlandDancerSpec(
    role: HighlandRole.elder,
    heightScale: 1.02,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF4D1E2E),
    accentCol: Color(0xFFC83830),
    trimCol: Color(0xFFFFDC70),
    scarfCol: Color(0xFFFFCE70),
    holdsBothHands: true,
  ),
  // 5: Red Dao Woman (iconic tall scarlet embroidered crown & silver coins)
  HighlandDancerSpec(
    role: HighlandRole.womanDao,
    heightScale: 0.96,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF1D2752),
    accentCol: Color(0xFFE32830),
    trimCol: Color(0xFFFFE48C),
    scarfCol: Color(0xFFFF7A7A),
    holdsBothHands: true,
  ),
  // 6: Highland Boy Child (~0.72x scale, festive vest & pom-pom cap, playful hop)
  HighlandDancerSpec(
    role: HighlandRole.boyChild,
    heightScale: 0.72,
    isWoman: false,
    isChild: true,
    hasSkirt: false,
    primaryCol: Color(0xFF223062),
    accentCol: Color(0xFFE63E38),
    trimCol: Color(0xFF48DCCB),
    scarfCol: Color(0xFFFFCA68),
    holdsBothHands: true,
  ),
  // 7: Highland Brocade Man (Tây Nguyên / Mường woven tunic)
  HighlandDancerSpec(
    role: HighlandRole.manXoang,
    heightScale: 1.03,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF281E3E),
    accentCol: Color(0xFFD63232),
    trimCol: Color(0xFFFFD05A),
    scarfCol: Color(0xFFFFB85C),
    holdsBothHands: true,
  ),
  // 8: Flower H'Mông Woman (vivid multi-band pleated swirling brocade skirt)
  HighlandDancerSpec(
    role: HighlandRole.womanHmongFlower,
    heightScale: 0.95,
    isWoman: true,
    isChild: false,
    hasSkirt: true,
    primaryCol: Color(0xFF2B2C66),
    accentCol: Color(0xFFEC4050),
    trimCol: Color(0xFF34E2D0),
    scarfCol: Color(0xFFFF9AD4),
    holdsBothHands: true,
  ),
  // 9: Highland Festival Drum Man
  HighlandDancerSpec(
    role: HighlandRole.manDrum,
    heightScale: 1.01,
    isWoman: false,
    isChild: false,
    hasSkirt: false,
    primaryCol: Color(0xFF202D5A),
    accentCol: Color(0xFFDD3A30),
    trimCol: Color(0xFFFFD664),
    scarfCol: Color(0xFFFFC468),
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
    required this.headTilt,
    required this.singPhase,
    required this.joyBounce,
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
  final double headTilt;
  final double singPhase;
  final double joyBounce;
}

const double _tau = math.pi * 2;
const Color _fireRim = Color(0xFFFFAE44);
const Color _fireHot = Color(0xFFFFEA9E);
const Color _skinBright = Color(0xFFFFDFC4);
const Color _skinLit = Color(0xFFF6C6A0);
const Color _skinMid = Color(0xFFE0A37E);
const Color _skinShadow = Color(0xFFAC7054);
const Color _silver = Color(0xFFF4F8FF);
const Color _gold = Color(0xFFFFDC76);
const Color _hairDark = Color(0xFF181022);
const Color _hairHighlight = Color(0xFF4F3044);
const Color _hairSilver = Color(0xFFECEEF6);
const Color _eyeDark = Color(0xFF24131E);
const Color _smileCoral = Color(0xFFE65A64);
const Color _blushRose = Color(0xFFFF6E7E);

/// Computes joyful, fluid Múa Xòe choreography poses for all 10 dancers.
/// Tighter circle + larger scale + anatomical arm-reach clamping ensure
/// dancers hold hands warmly without grotesque rubber-stretched arms!
List<DancerPose> computeHighlandCirclePoses({
  required Offset danceCenter,
  required double rx,
  required double ry,
  required double sc,
  required double sec,
}) {
  const count = 10;
  // Joyful graceful orbital rotation around the bonfire
  final rot = -0.18 + sec * 0.38;
  final angles = List<double>.generate(count, (i) => rot + i * _tau / count);
  final bases = List<Offset>.generate(
    count,
    (i) => Offset(
      danceCenter.dx + math.cos(angles[i]) * rx,
      danceCenter.dy + math.sin(angles[i]) * ry,
    ),
  );

  final ks = List<double>.filled(count, 1.0);
  final hips = List<Offset>.filled(count, Offset.zero);
  final shoulders = List<Offset>.filled(count, Offset.zero);
  final heads = List<Offset>.filled(count, Offset.zero);
  final beats = List<double>.filled(count, 0.0);
  final lag1s = List<double>.filled(count, 0.0);
  final lag2s = List<double>.filled(count, 0.0);
  final headTilts = List<double>.filled(count, 0.0);
  final singPhases = List<double>.filled(count, 0.0);
  final joyBounces = List<double>.filled(count, 0.0);

  for (var i = 0; i < count; i++) {
    final spec = kHighlandCast[i];
    final depth = math.sin(angles[i]);
    final depth01 = (depth + 1.0) * 0.5;
    // Larger, richer hero proportions so costumes, faces & expressions shine!
    final k = (0.90 + 0.28 * depth01) * sc * 1.82 * spec.heightScale;
    ks[i] = k;

    // Lively Múa Xòe 0.78 Hz rhythmic bounce + cascading circle wave
    final beat = sec * _tau * 0.78 + i * (_tau / count);
    beats[i] = beat;
    lag1s[i] = math.sin(beat - 0.55);
    lag2s[i] = math.sin(beat - 1.15);

    // Smooth joyful rhythmic hop (kids leap & skip extra cheerfully!)
    final bounceRaw = math.pow((0.5 - 0.5 * math.cos(beat * 2.0)).clamp(0.0, 1.0), 0.75).toDouble();
    joyBounces[i] = bounceRaw;
    final hopAmp = spec.isChild ? 4.4 : 2.6;
    final hop = bounceRaw * hopAmp * k;

    // Playful joyful body sway & Khèn Mông performer dynamic lean
    final khenLean = spec.role == HighlandRole.manKhen ? math.sin(sec * 2.6) * 2.8 * k : 0.0;
    final sway = math.sin(beat) * (spec.isChild ? 2.6 : 2.1) * k + khenLean;

    // Gentle happy head bob & playful tilt towards neighbors
    headTilts[i] = math.sin(beat * 1.0 + i * 0.7) * (spec.isChild ? 0.16 : 0.11);
    // Natural singing / laughing rhythm (alternating joyful voices around the fire!)
    singPhases[i] = 0.5 + 0.5 * math.sin(sec * 3.8 + i * 1.75);

    final legH = spec.isChild ? 13.8 * k : 16.8 * k;
    final torsoH = spec.isChild ? 12.2 * k : 14.4 * k;
    final neckHeadH = spec.isChild ? 5.8 * k : 5.4 * k;

    final hip = Offset(bases[i].dx + sway * 0.45, bases[i].dy - hop - legH);
    final shoulder = Offset(bases[i].dx + sway, hip.dy - torsoH);
    final head = Offset(
      shoulder.dx + sway * 0.18 + math.sin(headTilts[i]) * 1.8 * k,
      shoulder.dy - neckHeadH - bounceRaw * 0.4 * k,
    );

    hips[i] = hip;
    shoulders[i] = shoulder;
    heads[i] = head;
  }

  // Second pass: anatomically realistic hand-clasp targets!
  // Compute natural shoulder-to-hand reach (max ~17.5*k) and gracefully
  // raise/lower joined hands in a smooth travelling Múa Xòe celebration wave.
  final leftHands = List<Offset>.filled(count, Offset.zero);
  final rightHands = List<Offset>.filled(count, Offset.zero);

  for (var i = 0; i < count; i++) {
    final next = (i + 1) % count;
    final specA = kHighlandCast[i];
    final specB = kHighlandCast[next];
    final sA = shoulders[i];
    final sB = shoulders[next];
    final avgK = 0.5 * (ks[i] + ks[next]);

    // Joyful uplifted Múa Xòe hand wave (keeps clasped hands harmoniously around
    // chest/shoulder height — never poking across faces or stretching past anatomy!)
    final wavePhase = sec * 2.45 - i * (_tau / count) * 1.3;
    final waveLift = (math.sin(wavePhase) * 3.4 + 0.6) * avgK;
    final mid = Offset.lerp(sA, sB, 0.5)!;
    final targetClasp = Offset(mid.dx, mid.dy + 3.2 * avgK - waveLift);

    if (specA.holdsBothHands && specB.holdsBothHands) {
      // Natural clasped reach (shoulder offset ~4.5 + upper 8.4 + lower 8.2 = ~21.1*k each)
      // so adjacent dancers genuinely clasp hands warmly with zero detached gap!
      final maxNaturalSpan = (ks[i] + ks[next]) * 20.4;
      final span = (sB - sA).distance;
      if (span <= maxNaturalSpan) {
        rightHands[i] = targetClasp;
        leftHands[next] = targetClasp;
      } else {
        final dir = (sB - sA) / span;
        final reachA = ks[i] * 18.2;
        final reachB = ks[next] * 18.2;
        rightHands[i] = Offset(sA.dx + dir.dx * reachA, targetClasp.dy);
        leftHands[next] = Offset(sB.dx - dir.dx * reachB, targetClasp.dy);
      }
    } else {
      final dirA = (sB.dx >= sA.dx) ? 1.0 : -1.0;
      if (specA.holdsBothHands) {
        rightHands[i] = Offset(
          sA.dx + dirA * 9.8 * ks[i],
          sA.dy - 1.2 * ks[i] - math.sin(sec * 2.9 + i) * 2.6 * ks[i],
        );
      } else {
        rightHands[i] = Offset(sA.dx + 4.4 * ks[i], sA.dy + 0.4 * ks[i]);
      }
      if (specB.holdsBothHands) {
        leftHands[next] = Offset(
          sB.dx - dirA * 9.8 * ks[next],
          sB.dy - 1.2 * ks[next] - math.cos(sec * 2.9 + next) * 2.6 * ks[next],
        );
      } else {
        leftHands[next] = Offset(sB.dx - 2.0 * ks[next], sB.dy + 0.6 * ks[next]);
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
      headTilt: headTilts[i],
      singPhase: singPhases[i],
      joyBounce: joyBounces[i],
    );
  });
}

/// Exact 2-bone analytical Inverse Kinematics for natural upper-arm + forearm bending.
/// Guarantees realistic elbow crease and prevents unnatural rubber-limb stretching.
({Offset elbow, Offset clampedHand}) _solveArmIk(
  Offset shoulder,
  Offset targetHand,
  double upperLen,
  double lowerLen,
) {
  final delta = targetHand - shoulder;
  final rawDist = delta.distance;
  final maxReach = math.max(1e-4, (upperLen + lowerLen) * 0.985);
  final minReach = math.min(
    maxReach,
    (upperLen - lowerLen).abs() + math.min(0.5, maxReach * 0.25),
  );
  final d = rawDist.clamp(minReach, maxReach);

  final ux = rawDist > 1e-4 ? delta.dx / rawDist : 1.0;
  final uy = rawDist > 1e-4 ? delta.dy / rawDist : 0.0;
  final hand = rawDist > maxReach
      ? Offset(shoulder.dx + ux * maxReach, shoulder.dy + uy * maxReach)
      : targetHand;

  // Law of cosines for shoulder->elbow projection
  final a = ((upperLen * upperLen - lowerLen * lowerLen + d * d) / (2.0 * d)).clamp(0.0, upperLen);
  final h = math.sqrt(math.max(0.0, upperLen * upperLen - a * a));

  final px = shoulder.dx + ux * a;
  final py = shoulder.dy + uy * a;

  // Choose the downward-bending elbow candidate (natural relaxed dance posture)
  final c1 = Offset(px - uy * h, py + ux * h);
  final c2 = Offset(px + uy * h, py - ux * h);
  final elbow = c1.dy >= c2.dy ? c1 : c2;
  return (elbow: elbow, clampedHand: hand);
}

/// Builds a filled, smoothly contoured 2-segment tapered limb path.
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

/// Paints a flowing luminous Múa Xòe silk ribbon & golden clasp glow linking
/// two dancers' joined hands!
void paintDancerHandLink(
  Canvas c,
  DancerPose a,
  DancerPose b,
  double sc,
  double sec,
  double sceneAlpha,
) {
  if (!a.spec.holdsBothHands || !b.spec.holdsBothHands) return;
  final pA = a.rightHand;
  final pB = b.leftHand;
  final clasp = Offset.lerp(pA, pB, 0.5)!;
  final depth01 = (0.5 * (a.depth + b.depth) + 1.0) * 0.5;
  final alpha = (0.44 + 0.30 * depth01) * sceneAlpha;
  if (alpha <= 0.01) return;

  // Soft woven silk link ONLY if a wide perspective gap remains, painted with
  // warm natural brocade tone (never neon glowing energy tethers!).
  if ((pB - pA).distance > 4.5 * sc) {
    final sag = 3.2 * sc + math.sin(sec * 3.0 + a.index) * 1.1 * sc;
    final bridge = Path()
      ..moveTo(pA.dx, pA.dy)
      ..quadraticBezierTo(clasp.dx, clasp.dy + sag, pB.dx, pB.dy);
    c.drawPath(
      bridge,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.9 * sc
        ..color = withA(a.spec.scarfCol, alpha * 0.52),
    );
  } else {
    // Warm skin-to-skin clasped hands highlight between neighbors!
    c.drawCircle(
      clasp,
      2.35 * sc,
      pooledPaint()..color = withA(_skinBright, 0.90 * sceneAlpha),
    );
  }

  // Subtle trailing silk dance scarf draping gracefully from clasped hands
  // (skip directly across foreground campfire flames to keep fire crisp!).
  final sway = math.sin(sec * 3.0 + a.index * 1.2) * 4.2 * sc;
  final drop = (9.5 + 2.5 * math.cos(sec * 2.4 + a.index)) * sc;
  final scarf = Path()
    ..moveTo(clasp.dx, clasp.dy)
    ..cubicTo(
      clasp.dx + sway * 0.65,
      clasp.dy + drop * 0.42,
      clasp.dx - sway * 0.45,
      clasp.dy + drop * 0.82,
      clasp.dx + sway * 0.92,
      clasp.dy + drop,
    );
  c.drawPath(
    scarf,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.75 * sc
      ..color = withA(a.spec.scarfCol, alpha * 0.50),
  );

  // Delicate golden festival spark at clasped hands
  if (depth01 > 0.40) {
    final sparkle = 0.55 + 0.45 * math.sin(sec * 4.2 + a.index * 1.7);
    star4(c, clasp, 2.4 * sc * sparkle, _fireHot, alpha * 0.36 * sparkle);
  }
}

/// Paints one richly detailed, expressive, joyfully dancing Highland Dancer.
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
  // Back-arc & side dancers show warm expressive faces!
  final facingViewer = pose.depth < 0.22;
  final dirToFire = ((fire.dx - pose.base.dx) / (88.0 * sc)).clamp(-1.0, 1.0);
  final fireRimAlpha = (0.54 + 0.40 * depth01) * firePulse * sceneAlpha;
  final rimShift = Offset(dirToFire * 1.35 * k, -0.35 * k);
  final trailDir = -pose.tangentX;

  // 1. Grounded soft firelit contact shadow on the festival courtyard
  c.drawOval(
    Rect.fromCenter(
      center: pose.base.translate(0, 1.8 * k),
      width: (spec.hasSkirt ? 21.5 : 16.5) * k,
      height: 5.2 * k,
    ),
    pooledPaint()..color = withA(const Color(0xFF07030D), 0.50 * sceneAlpha),
  );

  // 2. Soft brocade sash trailing naturally behind women (zero neon streaks over neighbors)
  if (spec.isWoman && !spec.isChild) {
    final scarfPath = Path()
      ..moveTo(pose.shoulder.dx, pose.shoulder.dy + 3.5 * k)
      ..cubicTo(
        pose.shoulder.dx + trailDir * 6.5 * k + pose.lag1 * 2.2 * k,
        pose.shoulder.dy + 2.2 * k,
        pose.shoulder.dx + trailDir * 11.2 * k + pose.lag2 * 3.0 * k,
        pose.shoulder.dy + 6.5 * k,
        pose.shoulder.dx + trailDir * 14.5 * k + pose.lag2 * 3.6 * k,
        pose.shoulder.dy + 4.8 * k - pose.lag1 * 1.8 * k,
      );
    c.drawPath(
      scarfPath,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4 * k
        ..color = withA(spec.scarfCol, 0.34 * sceneAlpha),
    );
  }

  // 3. Lively Stepping & Hopping Legs + Embroidered Xà Cạp & Footwear
  final stepL = math.sin(pose.beat);
  final stepR = -stepL;
  final kickAmp = spec.isChild ? 4.4 : 2.9;
  final liftL = math.max(0.0, math.cos(pose.beat)) * kickAmp * k;
  final liftR = math.max(0.0, -math.cos(pose.beat)) * kickAmp * k;

  final hipL = pose.hip.translate(-2.3 * k, 0);
  final hipR = pose.hip.translate(2.3 * k, 0);
  final footL = Offset(pose.base.dx - 3.3 * k + stepL * 4.0 * k, pose.base.dy - liftL);
  final footR = Offset(pose.base.dx + 3.3 * k + stepR * 4.0 * k, pose.base.dy - liftR);
  final kneeL = Offset.lerp(hipL, footL, 0.48)!.translate(pose.tangentX * 1.9 * k, -liftL * 0.42);
  final kneeR = Offset.lerp(hipR, footR, 0.48)!.translate(pose.tangentX * 1.9 * k, -liftR * 0.42);

  final legTopR = spec.hasSkirt ? 2.15 * k : 2.75 * k;
  final legMidR = spec.hasSkirt ? 1.65 * k : 2.15 * k;
  final legBotR = spec.hasSkirt ? 1.15 * k : 1.55 * k;

  final legCol = spec.hasSkirt
      ? Color.lerp(const Color(0xFF2B2240), const Color(0xFF4B374D), depth01)!
      : Color.lerp(const Color(0xFF1A1F3C), const Color(0xFF10142A), depth01)!;

  for (final leg in [(hipL, kneeL, footL), (hipR, kneeR, footR)]) {
    final path = _taperedLimbPath(leg.$1, leg.$2, leg.$3, legTopR, legMidR, legBotR);
    c.drawPath(
      path.shift(rimShift * 0.72),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..color = withA(_fireRim, fireRimAlpha * 0.48),
    );
    c.drawPath(path, pooledPaint()..color = withA(legCol, sceneAlpha));
    // Embroidered ankle cuff wrap
    final ankle = Offset.lerp(leg.$2, leg.$3, 0.82)!;
    c.drawLine(
      ankle.translate(-legBotR * 1.1, 0),
      ankle.translate(legBotR * 1.1, 0),
      pooledPaint()
        ..strokeWidth = 1.3 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.trimCol, 0.92 * sceneAlpha),
    );
    // Traditional embroidered highland slipper
    c.drawOval(
      Rect.fromCenter(center: leg.$3.translate(pose.tangentX * 1.1 * k, 0.35 * k), width: 4.1 * k, height: 2.1 * k),
      pooledPaint()..color = withA(const Color(0xFF170F20), sceneAlpha),
    );
    c.drawCircle(
      leg.$3.translate(pose.tangentX * 1.8 * k, 0.2 * k),
      0.55 * k,
      pooledPaint()..color = withA(spec.accentCol, 0.85 * sceneAlpha),
    );
  }

  // 4. Sculpted Sleeved Arms with 2-Bone Analytical IK (ZERO rubber stretch!)
  final shW = spec.isWoman ? 4.2 * k : 5.2 * k;
  final shL = pose.shoulder.translate(-shW, 1.7 * k);
  final shR = pose.shoulder.translate(shW, 1.7 * k);

  final screenLeftHand = pose.leftHand.dx <= pose.rightHand.dx ? pose.leftHand : pose.rightHand;
  final screenRightHand = pose.leftHand.dx <= pose.rightHand.dx ? pose.rightHand : pose.leftHand;

  final sleeveCol = Color.lerp(spec.primaryCol, spec.accentCol, spec.role == HighlandRole.womanThai ? 0.88 : 0.16)!;
  final sleeveRimCol = withA(_fireRim, fireRimAlpha * 0.65);

  final upperLen = (spec.isChild ? 7.3 : 8.4) * k;
  final lowerLen = (spec.isChild ? 7.1 : 8.2) * k;

  void drawArm(Offset sh, Offset targetHand) {
    final ik = _solveArmIk(sh, targetHand, upperLen, lowerLen);
    final el = ik.elbow;
    final hand = ik.clampedHand;

    final armPath = _taperedLimbPath(sh, el, hand, 2.35 * k, 1.75 * k, 1.22 * k);
    c.drawPath(
      armPath.shift(rimShift * 0.82),
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..color = sleeveRimCol,
    );
    c.drawPath(armPath, pooledPaint()..color = withA(sleeveCol, sceneAlpha));

    // Authentic triple-band embroidered highland sleeve stripes perpendicular to forearm
    final fVec = hand - el;
    final fLen = fVec.distance;
    if (fLen > 0.5) {
      final perp = Offset(-fVec.dy / fLen, fVec.dx / fLen);
      for (final band in [
        (0.78, 1.32, 1.45, spec.trimCol),
        (0.58, 1.42, 1.28, spec.accentCol),
        (0.42, 1.48, 0.90, _gold),
      ]) {
        final pos = Offset.lerp(el, hand, band.$1)!;
        c.drawLine(
          pos - perp * (band.$2 * k),
          pos + perp * (band.$2 * k),
          pooledPaint()
            ..strokeWidth = band.$3 * k
            ..strokeCap = StrokeCap.round
            ..color = withA(band.$4, 0.94 * sceneAlpha),
        );
      }
    }

    // Warm firelit sculpted hand
    c.drawCircle(
      hand,
      1.55 * k,
      pooledPaint()..color = withA(Color.lerp(_skinShadow, _skinBright, facingViewer ? 0.84 : 0.48)!, sceneAlpha),
    );
  }

  drawArm(shL, screenLeftHand);
  drawArm(shR, screenRightHand);

  // 5. Contoured Torso & Authentic Geometric Thổ Cẩm Highland Garments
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

  // 6. Neck, Silver Torque, Expressive Singing/Laughing Face & Ethnic Headdress
  _paintHeadAndExpression(
    c,
    pose: pose,
    spec: spec,
    k: k,
    sec: sec,
    facingViewer: facingViewer,
    dirToFire: dirToFire,
    rimShift: rimShift,
    fireRimAlpha: fireRimAlpha,
    trailDir: trailDir,
    sceneAlpha: sceneAlpha,
  );

  // 7. Cultural Musical Instruments + Floating Golden Musical Notes (`♪ ♫`) & Laughter Sparkles!
  if (spec.role == HighlandRole.manKhen) {
    _paintKhenMong(c, pose, k, sec, sceneAlpha);
  } else if (spec.role == HighlandRole.manDrum) {
    _paintSlungDrum(c, pose, k, sec, sceneAlpha);
  }
  _paintJoyfulMusicAndSparkles(c, pose, k, sec, facingViewer, sceneAlpha);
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
  final waistW = shW * 0.76;
  final isThai = spec.role == HighlandRole.womanThai;

  // A. Swirling Multi-Pleat Brocade Skirt with Dynamic Spin Flare
  final baseFlare = isThai ? 10.2 : (spec.isChild ? 12.6 : 14.6);
  final flare = (baseFlare + 2.4 * pose.joyBounce) * k;
  final skirtSway = (pose.lag1 * 3.4 + trailDir * 3.1) * k;
  final skirtLen = isThai ? 16.0 * k : (spec.isChild ? 10.4 * k : 13.4 * k);
  final hemY = waist.dy + skirtLen;

  final skirt = Path()
    ..moveTo(waist.dx - waistW, waist.dy)
    ..cubicTo(
      waist.dx - flare * 0.68 + skirtSway * 0.4,
      waist.dy + skirtLen * 0.44,
      waist.dx - flare * 1.04 + skirtSway * 0.86,
      hemY - 1.5 * k,
      waist.dx - flare + skirtSway,
      hemY - 0.5 * k,
    );
  const pleats = 5;
  for (var p = 0; p < pleats; p++) {
    final u0 = p / pleats;
    final u1 = (p + 1) / pleats;
    final um = (u0 + u1) * 0.5;
    final xM = lerp(waist.dx - flare + skirtSway, waist.dx + flare + skirtSway, um);
    final x1 = lerp(waist.dx - flare + skirtSway, waist.dx + flare + skirtSway, u1);
    final waveDip = (2.0 + 1.0 * math.sin(pose.beat * 2.0 + p * 1.4)) * k;
    final arch = math.sin(um * math.pi) * 2.3 * k;
    skirt.quadraticBezierTo(xM, hemY + waveDip + arch, x1, hemY + arch * 0.65 - 0.35 * k);
  }
  skirt
    ..cubicTo(
      waist.dx + flare * 1.04 + skirtSway * 0.86,
      hemY - 1.5 * k,
      waist.dx + flare * 0.68 + skirtSway * 0.4,
      waist.dy + skirtLen * 0.44,
      waist.dx + waistW,
      waist.dy,
    )
    ..close();

  // Warm firelight glow behind swirling skirt
  c.drawPath(
    skirt.shift(rimShift),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireRim, fireRimAlpha * 0.70),
  );

  final skirtTopCol = Color.lerp(spec.primaryCol, const Color(0xFF141128), facingViewer ? 0.04 : 0.22)!;
  final skirtMidCol = Color.lerp(spec.primaryCol, spec.accentCol, isThai ? 0.20 : 0.46)!;
  c.drawPath(
    skirt,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        waist,
        Offset(waist.dx + skirtSway, hemY + 2 * k),
        [
          withA(skirtTopCol, sceneAlpha),
          withA(skirtMidCol, sceneAlpha),
          withA(Color.lerp(spec.accentCol, _fireRim, 0.28)!, sceneAlpha),
        ],
        const [0.0, 0.60, 1.0],
      ),
  );

  // Clipped interior: pleat folds + authentic woven geometric thổ cẩm diamonds!
  c.save();
  c.clipPath(skirt);
  final pleatP = pooledPaint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.82 * k
    ..color = withA(const Color(0xFF0A0614), 0.34 * sceneAlpha);
  for (var f = -2; f <= 2; f++) {
    c.drawLine(
      Offset(waist.dx + f * waistW * 0.42, waist.dy),
      Offset(waist.dx + skirtSway + f * flare * 0.42, hemY + 2 * k),
      pleatP,
    );
  }

  void drawBrocadeBand(double fracY, double thickness, Color col) {
    final by = waist.dy + skirtLen * fracY;
    final bw = lerp(waistW, flare * 1.05, fracY);
    final sx = skirtSway * fracY;
    final band = Path()
      ..moveTo(waist.dx - bw + sx, by)
      ..quadraticBezierTo(waist.dx + sx, by + 2.5 * k, waist.dx + bw + sx, by);
    c.drawPath(
      band,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..color = withA(col, 0.95 * sceneAlpha),
    );
  }

  drawBrocadeBand(0.64, 2.5 * k, spec.accentCol);
  drawBrocadeBand(0.79, 1.75 * k, spec.trimCol);
  drawBrocadeBand(0.90, 1.30 * k, _gold);

  // Woven thổ cẩm geometric diamond row (hoa văn hình thoi Tây Bắc!)
  final dRowY = waist.dy + skirtLen * 0.715;
  final dRowW = lerp(waistW, flare * 0.96, 0.715);
  final dRowSx = skirtSway * 0.715;
  final diaP = pooledPaint()..color = withA(_gold, 0.90 * sceneAlpha);
  for (var d = -2; d <= 2; d++) {
    final dx = waist.dx + dRowSx + d * dRowW * 0.36;
    final dy = dRowY + (1.0 - (d.abs() / 2.5)) * 1.2 * k;
    final r = 1.35 * k;
    final diamond = Path()
      ..moveTo(dx, dy - r)
      ..lineTo(dx + r * 0.85, dy)
      ..lineTo(dx, dy + r)
      ..lineTo(dx - r * 0.85, dy)
      ..close();
    c.drawPath(diamond, diaP);
  }
  c.restore();

  // Golden firelit shimmer hugging the swirling skirt hem
  c.drawPath(
    Path()
      ..moveTo(waist.dx - flare + skirtSway, hemY - 0.5 * k)
      ..quadraticBezierTo(waist.dx + skirtSway, hemY + 3.4 * k, waist.dx + flare + skirtSway, hemY - 0.5 * k),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1 * k
      ..color = withA(_fireHot, 0.78 * fireRimAlpha),
  );

  // B. Contoured Fitted Highland Bodice with natural waist & collar
  final bodice = Path()
    ..moveTo(sh.dx - 1.9 * k, sh.dy - 0.5 * k)
    ..quadraticBezierTo(sh.dx - shW * 0.75, sh.dy - 0.1 * k, sh.dx - shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(sh.dx - shW * 0.84, (sh.dy + waist.dy) * 0.55, waist.dx - waistW, waist.dy + 1.0 * k)
    ..quadraticBezierTo(waist.dx, waist.dy + 2.1 * k, waist.dx + waistW, waist.dy + 1.0 * k)
    ..quadraticBezierTo(sh.dx + shW * 0.84, (sh.dy + waist.dy) * 0.55, sh.dx + shW, sh.dy + 2.0 * k)
    ..quadraticBezierTo(sh.dx + shW * 0.75, sh.dy - 0.1 * k, sh.dx + 1.9 * k, sh.dy - 0.5 * k)
    ..close();

  final bodiceCol = isThai ? spec.accentCol : spec.primaryCol;
  c.drawPath(
    bodice.shift(rimShift * 0.7),
    pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(_fireRim, fireRimAlpha * 0.60),
  );
  c.drawPath(
    bodice,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        sh.translate(-shW, 0),
        sh.translate(shW, 8 * k),
        [
          withA(Color.lerp(bodiceCol, const Color(0xFF140E24), 0.16)!, sceneAlpha),
          withA(bodiceCol, sceneAlpha),
          withA(Color.lerp(bodiceCol, _fireRim, 0.28)!, sceneAlpha),
        ],
        const [0.0, 0.54, 1.0],
      ),
  );

  if (facingViewer) {
    final lapel = Path()
      ..moveTo(sh.dx - 2.3 * k, sh.dy + 0.8 * k)
      ..lineTo(sh.dx, sh.dy + 5.6 * k)
      ..lineTo(sh.dx + 2.3 * k, sh.dy + 0.8 * k);
    c.drawPath(
      lapel,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (spec.role == HighlandRole.womanDao ? 2.1 : 1.35) * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.role == HighlandRole.womanDao ? const Color(0xFFFF3232) : spec.trimCol, 0.96 * sceneAlpha),
    );
    // Gleaming vertical row of silver butterfly clasps (cúc bướm bạc áo cóm)
    for (var b = 0; b < 4; b++) {
      final by = lerp(sh.dy + 3.0 * k, waist.dy - 0.8 * k, b / 3.0);
      c.drawCircle(Offset(sh.dx, by), 0.72 * k, pooledPaint()..color = withA(_silver, 0.95 * sceneAlpha));
    }
  } else {
    c.drawRect(
      Rect.fromCenter(center: sh.translate(0, 3.6 * k), width: shW * 1.16, height: 3.6 * k),
      pooledPaint()..color = withA(spec.accentCol, 0.92 * sceneAlpha),
    );
    c.drawRect(
      Rect.fromCenter(center: sh.translate(0, 3.6 * k), width: shW * 0.72, height: 1.45 * k),
      pooledPaint()..color = withA(_gold, 0.94 * sceneAlpha),
    );
  }

  // C. Woven Waist Sash + fluttering embroidered sash ties
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: waist.translate(0, 0.5 * k), width: waistW * 2.16, height: 2.6 * k),
      Radius.circular(1.2 * k),
    ),
    pooledPaint()..color = withA(isThai ? spec.trimCol : spec.accentCol, 0.98 * sceneAlpha),
  );
  c.drawLine(
    Offset(waist.dx - waistW * 0.9, waist.dy + 0.5 * k),
    Offset(waist.dx + waistW * 0.9, waist.dy + 0.5 * k),
    pooledPaint()
      ..strokeWidth = 0.75 * k
      ..color = withA(_gold, 0.92 * sceneAlpha),
  );
  final sashEnd = Path()
    ..moveTo(waist.dx + trailDir * waistW * 0.65, waist.dy + 1.2 * k)
    ..quadraticBezierTo(
      waist.dx + trailDir * (waistW + 3.4 * k) + pose.lag1 * 1.6 * k,
      waist.dy + 5.8 * k,
      waist.dx + trailDir * (waistW + 5.2 * k) + pose.lag2 * 2.6 * k,
      waist.dy + 10.0 * k,
    );
  c.drawPath(
    sashEnd,
    pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65 * k
      ..strokeCap = StrokeCap.round
      ..color = withA(spec.trimCol, 0.90 * sceneAlpha),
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
  final sway = (pose.lag1 * 1.8 + trailDir * 1.6) * k;
  final hemY = hip.dy + (spec.role == HighlandRole.elder ? 6.6 : 4.2) * k;
  final hemW = shW * (spec.role == HighlandRole.elder ? 1.18 : 1.02);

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
      ..color = withA(_fireRim, fireRimAlpha * 0.66),
  );
  c.drawPath(
    tunic,
    pooledPaint()
      ..shader = ui.Gradient.linear(
        sh.translate(-shW, 0),
        hip.translate(hemW, 5 * k),
        [
          withA(Color.lerp(spec.primaryCol, const Color(0xFF0E0B1C), 0.20)!, sceneAlpha),
          withA(spec.primaryCol, sceneAlpha),
          withA(Color.lerp(spec.primaryCol, _fireRim, 0.26)!, sceneAlpha),
        ],
        const [0.0, 0.55, 1.0],
      ),
  );

  // Ceremonial Brocade Shoulder Mantle for the Village Elder (Già Làng)
  if (spec.role == HighlandRole.elder) {
    final mantle = Path()
      ..moveTo(sh.dx - shW * 1.12, sh.dy + 0.8 * k)
      ..lineTo(sh.dx + shW * 1.12, sh.dy + 0.8 * k)
      ..lineTo(sh.dx + shW * 1.06 + sway * 0.6, sh.dy + 9.0 * k)
      ..quadraticBezierTo(sh.dx + sway * 0.5, sh.dy + 11.2 * k, sh.dx - shW * 1.06 + sway * 0.6, sh.dy + 9.0 * k)
      ..close();
    c.drawPath(mantle, pooledPaint()..color = withA(const Color(0xFF8B1F28), 0.96 * sceneAlpha));
    c.drawPath(
      Path()
        ..moveTo(sh.dx - shW * 1.06 + sway * 0.6, sh.dy + 8.8 * k)
        ..quadraticBezierTo(sh.dx + sway * 0.5, sh.dy + 11.0 * k, sh.dx + shW * 1.06 + sway * 0.6, sh.dy + 8.8 * k),
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * k
        ..color = withA(_gold, 0.96 * sceneAlpha),
    );
  }

  // Embroidered geometric brocade hem bands
  c.drawLine(
    Offset(hip.dx - hemW * 0.94 + sway, hemY - 1.5 * k),
    Offset(hip.dx + hemW * 0.94 + sway, hemY - 1.5 * k),
    pooledPaint()
      ..strokeWidth = 1.8 * k
      ..color = withA(spec.accentCol, 0.96 * sceneAlpha),
  );
  c.drawLine(
    Offset(hip.dx - hemW * 0.92 + sway, hemY - 0.3 * k),
    Offset(hip.dx + hemW * 0.92 + sway, hemY - 0.3 * k),
    pooledPaint()
      ..strokeWidth = 0.95 * k
      ..color = withA(spec.trimCol, 0.96 * sceneAlpha),
  );

  if (spec.role == HighlandRole.manXoang || spec.role == HighlandRole.boyChild) {
    c.drawLine(
      Offset(sh.dx - shW * 0.65, sh.dy + 1.2 * k),
      Offset(hip.dx + hemW * 0.62, hip.dy - 1.0 * k),
      pooledPaint()
        ..strokeWidth = 2.1 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(spec.accentCol, 0.94 * sceneAlpha),
    );
    c.drawLine(
      Offset(sh.dx - shW * 0.65, sh.dy + 1.2 * k),
      Offset(hip.dx + hemW * 0.62, hip.dy - 1.0 * k),
      pooledPaint()
        ..strokeWidth = 0.8 * k
        ..color = withA(_gold, 0.92 * sceneAlpha),
    );
  } else if (facingViewer) {
    c.drawLine(
      Offset(sh.dx, sh.dy + 1.5 * k),
      Offset(hip.dx, hip.dy + 1.5 * k),
      pooledPaint()
        ..strokeWidth = 1.8 * k
        ..color = withA(spec.accentCol, 0.94 * sceneAlpha),
    );
    for (var b = 0; b < 3; b++) {
      c.drawCircle(
        Offset(sh.dx, lerp(sh.dy + 3.0 * k, hip.dy - 1.5 * k, b / 2.0)),
        0.68 * k,
        pooledPaint()..color = withA(_gold, 0.94 * sceneAlpha),
      );
    }
  }

  // Scarlet & gold woven waist sash
  final sashPos = Offset.lerp(sh, hip, 0.78)!;
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: sashPos, width: waistW * 2.14, height: 2.5 * k),
      Radius.circular(1.0 * k),
    ),
    pooledPaint()..color = withA(spec.accentCol, 0.98 * sceneAlpha),
  );
  c.drawLine(
    Offset(sashPos.dx - waistW * 0.92, sashPos.dy),
    Offset(sashPos.dx + waistW * 0.92, sashPos.dy),
    pooledPaint()
      ..strokeWidth = 0.8 * k
      ..color = withA(_gold, 0.92 * sceneAlpha),
  );
}

void _paintHeadAndExpression(
  Canvas c, {
  required DancerPose pose,
  required HighlandDancerSpec spec,
  required double k,
  required double sec,
  required bool facingViewer,
  required double dirToFire,
  required Offset rimShift,
  required double fireRimAlpha,
  required double trailDir,
  required double sceneAlpha,
}) {
  final head = pose.head;
  final sh = pose.shoulder;
  final headR = (spec.isChild ? 4.65 : 4.15) * k;

  // 1. Warm-skinned anatomical neck
  c.drawLine(
    Offset(sh.dx, sh.dy + 1.1 * k),
    Offset(head.dx, head.dy + headR * 0.72),
    pooledPaint()
      ..strokeWidth = (spec.isWoman ? 2.4 : 3.0) * k
      ..strokeCap = StrokeCap.round
      ..color = withA(Color.lerp(_skinShadow, _skinLit, facingViewer ? 0.80 : 0.42)!, sceneAlpha),
  );

  // 2. Gleaming Silver Neck Torque (Vòng Cổ Bạc) & pendant on highland women
  if (spec.isWoman && !spec.isChild) {
    c.drawArc(
      Rect.fromCenter(center: sh.translate(0, 0.55 * k), width: 7.4 * k, height: 3.9 * k),
      0.15,
      math.pi - 0.30,
      false,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(_silver, 0.96 * sceneAlpha),
    );
    if (facingViewer) {
      c.drawCircle(
        sh.translate(0, 2.55 * k),
        0.78 * k,
        pooledPaint()..color = withA(_silver, 0.95 * sceneAlpha),
      );
    }
  }

  // Rotate head slightly with the joyful dance tilt!
  c.save();
  c.translate(head.dx, head.dy);
  c.rotate(pose.headTilt);

  // 3. Flowing braided / swaying dark hair cascading gracefully down the back
  if (spec.isWoman && spec.role != HighlandRole.womanThai && spec.role != HighlandRole.womanDao) {
    final braid = Path()
      ..moveTo(trailDir * 1.2 * k, 1.6 * k)
      ..quadraticBezierTo(
        trailDir * 3.2 * k + pose.lag1 * 1.4 * k,
        5.5 * k,
        trailDir * 4.4 * k + pose.lag2 * 1.8 * k,
        8.8 * k,
      );
    c.drawPath(
      braid,
      pooledPaint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (spec.isChild ? 1.8 : 2.1) * k
        ..strokeCap = StrokeCap.round
        ..color = withA(_hairDark, 0.92 * sceneAlpha),
    );
    // Colorful silk ribbon bow at braid tip
    c.drawCircle(
      Offset(trailDir * 4.4 * k + pose.lag2 * 1.8 * k, 8.8 * k),
      0.92 * k,
      pooledPaint()..color = withA(spec.accentCol, 0.96 * sceneAlpha),
    );
  }

  // 4. Soft pre-baked radial warm golden firelight rim behind head (zero shader alloc & zero hard ring!)
  final rimCenter = rimShift * 0.65;
  final rimR = headR * 1.42;
  softGlow(c, rimCenter, rimR, rimR, _fireRim, fireRimAlpha * 0.32);

  // 5. Sculpted warm oval head & expressive smiling/singing anime-storybook face!
  final headRect = Rect.fromCenter(center: Offset.zero, width: headR * 1.92, height: headR * 2.10);
  if (facingViewer) {
    // Soft ears peeking out + gleaming silver earrings on women
    for (final side in const [-1.0, 1.0]) {
      c.drawCircle(
        Offset(side * headR * 0.92, headR * 0.08),
        headR * 0.22,
        pooledPaint()..color = withA(_skinMid, sceneAlpha),
      );
      if (spec.isWoman && !spec.isChild) {
        c.drawCircle(
          Offset(side * headR * 0.98, headR * 0.36),
          0.72 * k,
          pooledPaint()..color = withA(_silver, 0.92 * sceneAlpha),
        );
      }
    }

    // Firelit skin radial shading
    c.drawOval(
      headRect,
      pooledPaint()
        ..shader = ui.Gradient.radial(
          Offset(dirToFire * headR * 0.32, -headR * 0.14),
          headR * 1.48,
          [
            withA(_skinBright, sceneAlpha),
            withA(_skinLit, sceneAlpha),
            withA(_skinShadow, sceneAlpha),
          ],
          const [0.0, 0.56, 1.0],
        ),
    );

    // Sculpted layered hair crown & soft side bangs framing forehead
    final hairBase = spec.role == HighlandRole.elder ? _hairSilver : _hairDark;
    c.drawArc(
      headRect.inflate(0.28 * k),
      math.pi * 1.02,
      math.pi * 0.96,
      true,
      pooledPaint()..color = withA(hairBase, sceneAlpha),
    );
    // Soft side-swept forehead bangs
    final bangs = Path()
      ..moveTo(-headR * 0.92, -headR * 0.12)
      ..quadraticBezierTo(-headR * 0.45, -headR * 0.56, 0.0, -headR * 0.28)
      ..quadraticBezierTo(headR * 0.45, -headR * 0.56, headR * 0.92, -headR * 0.12)
      ..quadraticBezierTo(headR * 0.55, -headR * 0.92, 0.0, -headR * 0.96)
      ..quadraticBezierTo(-headR * 0.55, -headR * 0.92, -headR * 0.92, -headR * 0.12)
      ..close();
    c.drawPath(bangs, pooledPaint()..color = withA(hairBase, sceneAlpha));

    // Rosy warm firelit blushing cheeks
    for (final side in const [-1.0, 1.0]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(side * headR * 0.42, headR * 0.24), width: headR * 0.44, height: headR * 0.28),
        pooledPaint()..color = withA(_blushRose, 0.38 * sceneAlpha),
      );
    }

    // Expressive joyful eyes: happy crescent laughing arcs (`^ ^`) or sparkling eyes!
    final isLaughingCrescent = pose.singPhase > 0.42 || spec.isChild || spec.role == HighlandRole.elder;
    final eyeY = -headR * 0.02;
    final eyeSpacing = headR * 0.36;
    final eyeStroke = pooledPaint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (0.72 * k).clamp(0.85, 2.2)
      ..strokeCap = StrokeCap.round
      ..color = withA(_eyeDark, 0.95 * sceneAlpha);

    for (final side in const [-1.0, 1.0]) {
      final ex = side * eyeSpacing;
      // Soft joyful lifted eyebrow
      c.drawArc(
        Rect.fromCenter(center: Offset(ex, eyeY - headR * 0.22), width: headR * 0.32, height: headR * 0.16),
        math.pi * 1.12,
        math.pi * 0.76,
        false,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (0.50 * k).clamp(0.65, 1.5)
          ..strokeCap = StrokeCap.round
          ..color = withA(spec.role == HighlandRole.elder ? _hairSilver : _eyeDark, 0.80 * sceneAlpha),
      );

      if (isLaughingCrescent) {
        // Joyful smiling crescent eye arc (`◡` inverted -> happy `◠`!)
        c.drawArc(
          Rect.fromCenter(center: Offset(ex, eyeY + headR * 0.04), width: headR * 0.34, height: headR * 0.26),
          math.pi * 1.12,
          math.pi * 0.76,
          false,
          eyeStroke,
        );
      } else {
        // Sparkling warm expressive anime eye with golden firelight glint
        c.drawOval(
          Rect.fromCenter(center: Offset(ex, eyeY), width: headR * 0.28, height: headR * 0.30),
          pooledPaint()..color = withA(_eyeDark, 0.96 * sceneAlpha),
        );
        c.drawCircle(
          Offset(ex + dirToFire * headR * 0.05, eyeY - headR * 0.06),
          headR * 0.08,
          pooledPaint()..color = withA(_fireHot, 0.96 * sceneAlpha),
        );
      }
    }

    // Expressive happy singing/laughing mouth (open joyful smile when singing, warm grin otherwise!)
    if (spec.role != HighlandRole.manKhen) {
      final mouthY = headR * 0.38;
      if (pose.singPhase > 0.56) {
        // Open joyful singing/laughing mouth (`D` shape with cute bright teeth flash)
        final mw = headR * (0.40 + 0.14 * pose.singPhase);
        final mh = headR * (0.24 + 0.14 * pose.singPhase);
        final mouthRect = Rect.fromCenter(center: Offset(0, mouthY), width: mw, height: mh);
        c.drawArc(
          mouthRect,
          0.0,
          math.pi,
          true,
          pooledPaint()..color = withA(_smileCoral, 0.94 * sceneAlpha),
        );
        c.drawLine(
          Offset(-mw * 0.42, mouthY + mh * 0.06),
          Offset(mw * 0.42, mouthY + mh * 0.06),
          pooledPaint()
            ..strokeWidth = (0.55 * k).clamp(0.7, 1.5)
            ..strokeCap = StrokeCap.round
            ..color = withA(const Color(0xFFFFF8F2), 0.90 * sceneAlpha),
        );
      } else {
        // Sweet curved happy smile
        c.drawArc(
          Rect.fromCenter(center: Offset(0, mouthY - headR * 0.06), width: headR * 0.44, height: headR * 0.30),
          0.18,
          math.pi - 0.36,
          false,
          pooledPaint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (0.68 * k).clamp(0.8, 1.9)
            ..strokeCap = StrokeCap.round
            ..color = withA(_smileCoral, 0.94 * sceneAlpha),
        );
      }
    }
  } else {
    // Front-arc dancer facing inward toward bonfire: sculpted glossy hair back,
    // soft warm firelight contour & subtle highland chignon/braid silhouette!
    c.drawOval(
      headRect,
      pooledPaint()..color = withA(Color.lerp(_skinShadow, _skinLit, 0.34)!, sceneAlpha),
    );
    c.drawOval(
      headRect.deflate(0.06 * k),
      pooledPaint()
        ..shader = ui.Gradient.radial(
          Offset(dirToFire * headR * 0.42, -headR * 0.28),
          headR * 1.45,
          [
            withA(spec.role == HighlandRole.elder ? _hairSilver : _hairHighlight, sceneAlpha),
            withA(spec.role == HighlandRole.elder ? const Color(0xFF9EA2B8) : _hairDark, sceneAlpha),
          ],
        ),
    );
    // Delicate warm amber rim arc kissing only the fire-facing crown edge
    c.drawArc(
      headRect.deflate(0.22 * k),
      math.pi * 1.12,
      math.pi * 0.76,
      false,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 * k
        ..strokeCap = StrokeCap.round
        ..color = withA(_fireRim, fireRimAlpha * 0.42),
    );
    // Low woven hair chignon / bun at nape for highland women seen from behind
    if (spec.isWoman) {
      c.drawCircle(
        Offset(0, headR * 0.48),
        headR * 0.42,
        pooledPaint()..color = withA(_hairDark, sceneAlpha),
      );
      c.drawArc(
        Rect.fromCenter(center: Offset(0, headR * 0.48), width: headR * 0.78, height: headR * 0.78),
        0.3,
        math.pi - 0.6,
        false,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.75 * k
          ..color = withA(spec.trimCol, 0.82 * sceneAlpha),
      );
    }
  }

  // 6. Authentic Ethnic Headdresses (distinct sculpted silhouette per group!)
  switch (spec.role) {
    case HighlandRole.womanDao:
      final crown = RRect.fromRectAndCorners(
        Rect.fromCenter(center: Offset(0, -headR * 0.86), width: headR * 2.55, height: headR * 1.52),
        topLeft: Radius.circular(headR * 0.55),
        topRight: Radius.circular(headR * 0.55),
        bottomLeft: Radius.circular(headR * 0.25),
        bottomRight: Radius.circular(headR * 0.25),
      );
      c.drawRRect(crown, pooledPaint()..color = withA(const Color(0xFFDC222A), sceneAlpha));
      c.drawLine(
        Offset(-headR * 1.15, -headR * 0.84),
        Offset(headR * 1.15, -headR * 0.84),
        pooledPaint()
          ..strokeWidth = 1.25 * k
          ..color = withA(_gold, 0.94 * sceneAlpha),
      );
      for (var s = -2; s <= 2; s++) {
        c.drawCircle(
          Offset(s * headR * 0.45, -headR * 0.38),
          0.65 * k,
          pooledPaint()..color = withA(_silver, 0.96 * sceneAlpha),
        );
      }
      for (final side in const [-1.0, 1.0]) {
        c.drawLine(
          Offset(side * headR * 1.15, -headR * 0.2),
          Offset(side * headR * 1.35 + pose.lag1 * k, headR * 0.9),
          pooledPaint()
            ..strokeWidth = 1.3 * k
            ..color = withA(const Color(0xFFFF4242), sceneAlpha),
        );
      }

    case HighlandRole.womanThai:
      c.drawCircle(
        Offset(0, -headR * 1.16),
        headR * 0.62,
        pooledPaint()..color = withA(_hairDark, sceneAlpha),
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, -headR * 0.72), width: headR * 2.25, height: headR * 0.64),
          Radius.circular(headR * 0.32),
        ),
        pooledPaint()..color = withA(const Color(0xFF221B3E), sceneAlpha),
      );
      c.drawLine(
        Offset(-headR * 0.95, -headR * 0.72),
        Offset(headR * 0.95, -headR * 0.72),
        pooledPaint()
          ..strokeWidth = 1.15 * k
          ..color = withA(const Color(0xFFFF527A), 0.96 * sceneAlpha),
      );
      c.drawLine(
        Offset(-headR * 0.88, -headR * 1.25),
        Offset(headR * 0.88, -headR * 1.05),
        pooledPaint()
          ..strokeWidth = 0.9 * k
          ..color = withA(_silver, 0.96 * sceneAlpha),
      );

    case HighlandRole.womanHmong:
    case HighlandRole.womanHmongFlower:
      c.drawOval(
        Rect.fromCenter(center: Offset(0, -headR * 0.74), width: headR * 2.55, height: headR * 1.04),
        pooledPaint()..color = withA(spec.primaryCol, sceneAlpha),
      );
      c.drawArc(
        Rect.fromCenter(center: Offset(0, -headR * 0.74), width: headR * 2.40, height: headR * 0.82),
        0.1,
        math.pi - 0.2,
        false,
        pooledPaint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 * k
          ..color = withA(spec.accentCol, 0.96 * sceneAlpha),
      );
      c.drawCircle(
        Offset(headR * 1.14, -headR * 0.45),
        1.15 * k,
        pooledPaint()..color = withA(spec.trimCol, 0.96 * sceneAlpha),
      );

    case HighlandRole.girlChild:
    case HighlandRole.boyChild:
      final cap = Rect.fromCenter(center: Offset(0, -headR * 0.45), width: headR * 2.18, height: headR * 1.40);
      c.drawArc(cap, math.pi, math.pi, true, pooledPaint()..color = withA(spec.accentCol, sceneAlpha));
      c.drawLine(
        Offset(-headR * 1.02, -headR * 0.42),
        Offset(headR * 1.02, -headR * 0.42),
        pooledPaint()
          ..strokeWidth = 1.38 * k
          ..strokeCap = StrokeCap.round
          ..color = withA(_gold, 0.98 * sceneAlpha),
      );
      final pomBounce = pose.lag1 * 1.05 * k;
      if (spec.role == HighlandRole.girlChild) {
        c.drawCircle(
          Offset(-headR * 0.86, -headR * 0.96 + pomBounce),
          1.85 * k,
          pooledPaint()..color = withA(const Color(0xFFFF5272), sceneAlpha),
        );
        c.drawCircle(
          Offset(headR * 0.86, -headR * 0.96 - pomBounce),
          1.85 * k,
          pooledPaint()..color = withA(_gold, sceneAlpha),
        );
      } else {
        c.drawCircle(
          Offset(0, -headR * 1.26 + pomBounce),
          1.95 * k,
          pooledPaint()..color = withA(const Color(0xFFFF463C), sceneAlpha),
        );
      }

    case HighlandRole.elder:
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, -headR * 0.68), width: headR * 2.35, height: headR * 0.96),
          Radius.circular(headR * 0.45),
        ),
        pooledPaint()..color = withA(const Color(0xFF861B24), sceneAlpha),
      );
      c.drawLine(
        Offset(-headR * 1.05, -headR * 0.68),
        Offset(headR * 1.05, -headR * 0.68),
        pooledPaint()
          ..strokeWidth = 1.2 * k
          ..color = withA(_gold, 0.96 * sceneAlpha),
      );
      if (facingViewer) {
        // Warm smiling elder's flowing silver beard
        c.drawArc(
          Rect.fromCenter(center: Offset(0, headR * 0.64), width: headR * 1.15, height: headR * 0.85),
          0.22,
          math.pi - 0.44,
          false,
          pooledPaint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.55 * k
            ..strokeCap = StrokeCap.round
            ..color = withA(_hairSilver, 0.92 * sceneAlpha),
        );
      }

    case HighlandRole.manKhen:
    case HighlandRole.manXoang:
    case HighlandRole.manDrum:
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(0, -headR * 0.52), width: headR * 2.15, height: headR * 0.54),
          Radius.circular(headR * 0.25),
        ),
        pooledPaint()..color = withA(spec.accentCol, sceneAlpha),
      );
      c.drawLine(
        Offset(-headR * 0.95, -headR * 0.52),
        Offset(headR * 0.95, -headR * 0.52),
        pooledPaint()
          ..strokeWidth = 0.8 * k
          ..color = withA(_gold, 0.90 * sceneAlpha),
      );
  }

  c.restore();
}

/// Paints floating golden musical notes (`♪ ♫`) & joyful festival sparkles rising
/// from the Khèn Mông performer, festival drum, and singing dancers!
void _paintJoyfulMusicAndSparkles(
  Canvas c,
  DancerPose pose,
  double k,
  double sec,
  bool facingViewer,
  double sceneAlpha,
) {
  final isMusician = pose.spec.role == HighlandRole.manKhen || pose.spec.role == HighlandRole.manDrum;
  final isSinger = facingViewer && (pose.index % 3 == 0 || pose.spec.isChild);
  if (!isMusician && !isSinger) return;

  final noteCount = isMusician ? 2 : 1;
  for (var n = 0; n < noteCount; n++) {
    final ph = ((sec * 0.52) + pose.index * 0.23 + n * 0.48) % 1.0;
    final fade = smoothstep(0.0, 0.16, ph) * (1.0 - smoothstep(0.68, 1.0, ph)) * sceneAlpha;
    if (fade <= 0.02) continue;

    final nx = pose.head.dx + (isMusician ? 6.5 * k : (pose.index.isEven ? -5.0 * k : 5.0 * k)) +
        math.sin(ph * 5.5 + pose.index + n) * 4.5 * k;
    final ny = pose.head.dy - (6.0 + ph * 20.0) * k;
    final nScale = (0.78 + 0.30 * math.sin(ph * math.pi)) * k;
    final col = isMusician ? _fireHot : (pose.spec.isChild ? const Color(0xFFFFB2DC) : _gold);

    // Draw crisp glowing eighth-note (♪) vector glyph (zero font layout per frame!)
    final p = pooledPaint()
      ..blendMode = BlendMode.plus
      ..color = withA(col, 0.88 * fade);
    final stemP = pooledPaint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 * nScale
      ..strokeCap = StrokeCap.round
      ..color = withA(col, 0.88 * fade);

    c.drawOval(
      Rect.fromCenter(center: Offset(nx, ny), width: 2.3 * nScale, height: 1.7 * nScale),
      p,
    );
    c.drawLine(Offset(nx + 0.9 * nScale, ny), Offset(nx + 0.9 * nScale, ny - 4.4 * nScale), stemP);
    final flag = Path()
      ..moveTo(nx + 0.9 * nScale, ny - 4.4 * nScale)
      ..quadraticBezierTo(nx + 3.2 * nScale, ny - 3.4 * nScale, nx + 2.6 * nScale, ny - 1.6 * nScale);
    c.drawPath(flag, stemP);
  }
}

/// Paints an authentic curved bamboo Khèn Mông (highland mouth organ) held by dancer #2.
void _paintKhenMong(Canvas c, DancerPose pose, double k, double sec, double sceneAlpha) {
  final mouth = pose.head.translate(1.6 * k, 1.8 * k);
  final tilt = -0.24 + math.sin(sec * 2.6) * 0.16;
  final ks = k * 0.78;

  c.save();
  c.translate(mouth.dx, mouth.dy);
  c.rotate(tilt);

  final chest = Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(5.4 * ks, 1.2 * ks, 8.8 * ks, 3.8 * ks)
    ..quadraticBezierTo(4.8 * ks, 5.8 * ks, 0, 1.8 * ks)
    ..close();
  c.drawPath(chest, pooledPaint()..color = withA(const Color(0xFF64331C), sceneAlpha));

  final pipeP = pooledPaint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.05 * ks
    ..color = withA(const Color(0xFFF0C870), 0.98 * sceneAlpha);
  for (var p = 0; p < 6; p++) {
    final px = (4.0 + p * 1.12) * ks;
    final topLen = (8.2 + p * 2.2) * ks;
    final botLen = (3.8 + (5 - p) * 0.72) * ks;
    final pipe = Path()
      ..moveTo(px - 0.9 * ks, 3.2 * ks + botLen)
      ..quadraticBezierTo(px + 0.9 * ks, 1.8 * ks, px + (2.3 + p * 0.76) * ks, -topLen);
    c.drawPath(pipe, pipeP);
  }
  c.restore();
}

/// Paints a festive slung traditional highland hand-drum with subtle beat shockwave!
void _paintSlungDrum(Canvas c, DancerPose pose, double k, double sec, double sceneAlpha) {
  final ctr = pose.hip.translate(3.8 * k, -1.6 * k);
  final beatPh = (sec * 1.56) % 1.0;

  c.save();
  c.translate(ctr.dx, ctr.dy);
  c.rotate(0.28 + math.sin(sec * 3.1) * 0.08);
  c.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 7.4 * k, height: 5.2 * k),
      Radius.circular(1.8 * k),
    ),
    pooledPaint()..color = withA(const Color(0xFF962A1E), sceneAlpha),
  );
  c.drawOval(
    Rect.fromCenter(center: Offset(3.1 * k, 0), width: 2.3 * k, height: 4.9 * k),
    pooledPaint()..color = withA(const Color(0xFFF6DC9E), sceneAlpha),
  );
  // Subtle golden percussion pulse ring on drum strike
  if (beatPh < 0.45) {
    final u = beatPh / 0.45;
    c.drawCircle(
      Offset(3.5 * k, 0),
      (2.4 + 6.5 * u) * k,
      pooledPaint()
        ..blendMode = BlendMode.plus
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1.1 * (1.0 - u)) * k
        ..color = withA(_fireHot, (1.0 - u) * 0.60 * sceneAlpha),
    );
  }
  c.restore();
}
