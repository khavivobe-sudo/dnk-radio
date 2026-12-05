/// Shared 12.0-second 4-Act timeline of the 1,000-xu VIP gift
/// ("Vũ Điệu Sao Băng VIP"). The audio synth (`tools/gift_audio/synth.mjs`)
/// uses the EXACT same formulas so visuals, haptics, and music lock together.
library;

import 'dart:math' as math;

const int kVipDurationMs = 12000;
const double kVipSeconds = 12.0;

/// Act boundaries (seconds):
/// - Act I   (0.0–2.8 s): Nguyệt Quang & Long Vân Khởi Sóng
/// - Act II  (2.8–6.2 s): Vũ Điệu Lửa Trại & Mưa Sao Băng
/// - Act III (6.2–8.8 s): Ngàn Hoa Đăng Thăng Thiên
/// - Act IV  (8.8–12.0 s): Hào Khí Việt Nam — Trống Đồng & Bản Đồ Chữ S
const double kVipAct1EndSec = 2.8;

/// Hundreds of sky lanterns begin lifting off here and converge by [kVipRevealSec].
const double kVipLaunchSec = 6.2;

/// Grand Trống Đồng Đông Sơn & S-shaped Việt Nam reveal climax.
const double kVipRevealSec = 8.8;

/// Settled warm lub-dub heartbeat frequency during Act IV (8.8–11.8 s).
const double kVipSettledHeartbeatHz = 1.15;

/// Accelerating heartbeat beats from 0.6 s to 8.2 s (interval smoothly
/// accelerating from 0.88 s down to 0.30 s for genuine rising anticipation).
final List<double> kVipBeatSeconds = _beats();

List<double> _beats() {
  final out = <double>[];
  var t = 0.6;
  while (t <= 8.2 + 1e-9) {
    out.add(t);
    final p = ((t - 0.6) / (8.2 - 0.6)).clamp(0.0, 1.0);
    final interval = (0.88 - 0.58 * math.pow(p, 0.85)).clamp(0.30, 0.88);
    t += interval;
  }
  return List.unmodifiable(out);
}

/// 0..1 warm pulse on each accelerating pre-reveal heartbeat (0.6–8.2 s).
double vipBuildPulse(double sec) {
  if (sec < 0.55 || sec > kVipRevealSec) return 0;
  var best = 0.0;
  for (final b in kVipBeatSeconds) {
    final dt = sec - b;
    if (dt < -0.04 || dt > 0.34) continue;
    final lub = math.exp(-math.pow(dt / 0.055, 2));
    final dub = 0.58 * math.exp(-math.pow((dt - 0.145) / 0.055, 2));
    final v = (lub + dub).clamp(0.0, 1.0);
    if (v > best) best = v;
  }
  return best;
}

/// 0..1 warm settled lub-dub heartbeat of the revealed Việt Nam map at
/// 1.15 Hz during 8.8–11.8 s, aligned to [kVipRevealSec].
double vipHeartbeat(double sec) {
  if (sec < kVipRevealSec || sec >= kVipSeconds) return 0;
  final ph = ((sec - kVipRevealSec) * kVipSettledHeartbeatHz) % 1.0;
  final lub = math.exp(-math.pow(ph / 0.075, 2));
  final dub = 0.62 * math.exp(-math.pow((ph - 0.22) / 0.075, 2));
  final tailFade = sec <= 11.55
      ? 1.0
      : (1.0 - ((sec - 11.55) / 0.35).clamp(0.0, 1.0));
  return ((lub + dub) * tailFade).clamp(0.0, 1.0);
}
