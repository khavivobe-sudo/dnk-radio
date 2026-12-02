import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../painted/painted_gift_scene.dart';

/// Procedural 3D gift module — ten gifts built entirely from code.
///
/// ## Why a separate module
///
/// The catalogue's older scenes each own a full `CustomPainter` and hand-place
/// every gradient. That is fine for one hero gift, but ten of them written that
/// way drift apart visually and each one re-invents its sky, its starfield and
/// its particle loop. This module factors those out:
///
///  * [ProceduralSpec] — the shape of one gift: metadata plus one `paint`.
///  * [ProceduralGiftScene] — the adapter that lets a spec sit in the existing
///    `PaintedGiftAssets` registry and therefore be dispatched by the host with
///    no changes to the effect pipeline.
///  * `ProceduralKit` — the shared sky / starfield / spark / ground helpers.
///  * `ParticlePool` — a fixed-size, allocation-free particle set.
///
/// ## Combo escalation without mutable state
///
/// A gift's `count` arrives on `GiftEvent`, but `PaintedGiftScene.paint` only
/// receives progress. Rather than make the scenes stateful (which would break
/// the "scrub any frame deterministically" property the golden tests rely on),
/// the combo count is baked into an immutable copy: [withCombo] returns a new
/// scene whose `paint` sees the escalated value. The host only ever escalates
/// upward, so [withCombo] can safely return `this` when the requested count is
/// not larger than the current one — that keeps a 20-gift combo from
/// re-allocating a scene 20 times per second.
abstract class ProceduralSpec {
  const ProceduralSpec();

  /// Gift code. Permanent data contract — it must match the backend catalogue.
  String get code;

  /// Human name for the preview page.
  String get name;

  int get durationMs;

  /// Cheap approximation of the per-frame draw cost, for the QA budget.
  /// Kept at or below 60 like every other scene in the registry.
  int get drawBudget => 60;

  /// Paints one frame at normalised progress [t].
  ///
  /// [comboCount] is the escalated count (1 for a single gift). It should
  /// change *intensity* — more particles, brighter bloom, a wider fan — never
  /// the identity of the gift.
  void paint(
    Canvas canvas,
    Size size,
    double t,
    PaintedDetail detail,
    int comboCount,
  );
}

/// Registry-facing adapter. Host dispatches it exactly like a painted scene.
class ProceduralGiftScene extends PaintedGiftScene {
  const ProceduralGiftScene(this.spec, {this.comboCount = 1});

  final ProceduralSpec spec;
  final int comboCount;

  @override
  String get code => spec.code;

  @override
  String get name => spec.name;

  @override
  int get durationMs => spec.durationMs;

  @override
  int get drawBudget => spec.drawBudget;

  @override
  void paint(Canvas canvas, Size size, double t, PaintedDetail detail) =>
      spec.paint(canvas, size, t, detail, comboCount);

  /// Escalated copy. Returns `this` when nothing changes, because the host calls
  /// this on every repaint of a running combo.
  ProceduralGiftScene withCombo(int count) =>
      count <= comboCount ? this : ProceduralGiftScene(spec, comboCount: count);
}

/// Combo → intensity curves, shared so every gift escalates the same way.
///
/// Growth is logarithmic and capped: a 2-gift combo should visibly beat a 1, but
/// the 50th repeat must not try to draw 50× the geometry. The cap is what keeps
/// a spam burst inside the frame budget.
abstract final class Combo {
  /// 1.0 at one gift, ~2.4 at ten, capped at 3.2.
  static double energy(int comboCount) {
    final n = math.max(1, comboCount);
    return (1.0 + math.log(n) * 0.62).clamp(1.0, 3.2);
  }

  /// Particle multiplier. Deliberately gentler than [energy]: particles are the
  /// dominant per-frame cost, so they grow with the square root.
  static double particles(int comboCount) =>
      math.sqrt(energy(comboCount)).clamp(1.0, 1.8);

  /// 0 at one gift, 1 at a heavy combo — used for additive extras that should
  /// only appear once the gift is clearly repeated.
  static double excess(int comboCount) =>
      ((math.max(1, comboCount) - 1) / 9.0).clamp(0.0, 1.0);
}

/// The shared beat sheet for the ten procedural gifts.
///
/// Every scene uses the same four phases so a viewer can read any gift without
/// being taught its timing: assemble → settle → perform → dissolve.
abstract final class Beat {
  /// 0..1 — the subject assembling (scale/opacity in).
  static double enter(double t) => Curves.easeOutBack.transform(
        ((t - 0.02) / 0.26).clamp(0.0, 1.0),
      );

  /// 0..1 — the main performance window, used to drive loops.
  static double perform(double t) => ((t - 0.20) / 0.62).clamp(0.0, 1.0);

  /// 1..0 — the dissolve, starting at 78 %.
  static double leave(double t) => (1.0 - ((t - 0.78) / 0.22).clamp(0.0, 1.0));

  /// Overall alpha, slightly wider than the motion envelope so light lingers.
  static double alpha(double t) {
    if (t <= 0) return 0.0;
    if (t < 0.10) return Curves.easeOut.transform(t / 0.10);
    if (t > 0.84) return Curves.easeIn.transform((1.0 - t) / 0.16);
    return 1.0;
  }

  /// A slow, phase-shifted sine in -1..1 — the "breath" that stops a held pose
  /// from looking frozen.
  static double breath(double t, double phase, {double cycles = 1.6}) =>
      math.sin((t * cycles + phase) * math.pi * 2);
}
