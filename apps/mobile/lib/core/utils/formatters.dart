import 'package:intl/intl.dart';

/// Compact counts: 1.2K, 15.4K, 2.1M — the way live apps show audience numbers.
String formatCount(int n) {
  if (n < 1000) return '$n';
  if (n < 1000000) {
    final v = n / 1000.0;
    return '${_trim(v)}K';
  }
  final v = n / 1000000.0;
  return '${_trim(v)}M';
}

String _trim(double v) {
  final s = v.toStringAsFixed(v >= 100 ? 0 : 1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// `12.500` — Vietnamese thousands grouping for diamonds / money.
String formatThousands(int n) => NumberFormat.decimalPattern('vi_VN').format(n);

String formatVnd(int amount) => '${NumberFormat.decimalPattern('vi_VN').format(amount)}đ';

/// “vừa xong”, “3 phút trước”, “2 giờ trước”, “12/10/2026”.
String timeAgo(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 45) return 'vừa xong';
  if (diff.inMinutes < 60) return '${diff.inMinutes} phút trước';
  if (diff.inHours < 24) return '${diff.inHours} giờ trước';
  if (diff.inDays < 7) return '${diff.inDays} ngày trước';
  return DateFormat('dd/MM/yyyy').format(dt);
}

/// Exact Vietnamese user activity label counting accurately since logout / last active:
///  - Online: `"Đang hoạt động"`
///  - `< 1 phút`: `"Hoạt động vừa xong"`
///  - `< 60 phút`: `"Hoạt động X phút trước"`
///  - `< 24 giờ`: `"Hoạt động X giờ Y phút trước"` (or `"Hoạt động X giờ trước"` when Y == 0)
///  - `< 7 ngày`: `"Hoạt động X ngày Y giờ trước"` (or `"Hoạt động X ngày trước"` when Y == 0)
///  - `>= 7 ngày`: `"Hoạt động X ngày trước (dd/MM/yyyy)"`
/// Returns `''` when offline and [lastSeenAt] is null (e.g. hidden by user privacy).
String formatExactLastActive(
  DateTime? lastSeenAt, {
  bool isOnline = false,
  DateTime? now,
}) {
  if (isOnline) return 'Đang hoạt động';
  if (lastSeenAt == null) return '';
  final ref = now ?? DateTime.now();
  var diff = ref.difference(lastSeenAt);
  if (diff.isNegative) diff = Duration.zero;
  if (diff.inMinutes < 1) return 'Hoạt động vừa xong';
  if (diff.inMinutes < 60) return 'Hoạt động ${diff.inMinutes} phút trước';
  if (diff.inHours < 24) {
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    return m > 0 ? 'Hoạt động $h giờ $m phút trước' : 'Hoạt động $h giờ trước';
  }
  final d = diff.inDays;
  if (d < 7) {
    final h = diff.inHours.remainder(24);
    return h > 0 ? 'Hoạt động $d ngày $h giờ trước' : 'Hoạt động $d ngày trước';
  }
  return 'Hoạt động $d ngày trước (${DateFormat('dd/MM/yyyy').format(lastSeenAt.toLocal())})';
}

/// Compact activity label for tight rows (DM inbox, member lists):
/// `"Đang hoạt động"`, `"Vừa hoạt động"`, `"15p trước"`, `"2g 15p trước"`, `"3 ngày trước"`.
String formatCompactLastActive(
  DateTime? lastSeenAt, {
  bool isOnline = false,
  DateTime? now,
}) {
  if (isOnline) return 'Đang hoạt động';
  if (lastSeenAt == null) return '';
  final ref = now ?? DateTime.now();
  var diff = ref.difference(lastSeenAt);
  if (diff.isNegative) diff = Duration.zero;
  if (diff.inMinutes < 1) return 'Vừa hoạt động';
  if (diff.inMinutes < 60) return 'Hoạt động ${diff.inMinutes}p trước';
  if (diff.inHours < 24) {
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    return m > 0 ? 'Hoạt động ${h}g ${m}p trước' : 'Hoạt động ${h}g trước';
  }
  final d = diff.inDays;
  if (d < 7) {
    final h = diff.inHours.remainder(24);
    return h > 0 ? 'Hoạt động $d ngày ${h}g trước' : 'Hoạt động $d ngày trước';
  }
  return 'Hoạt động $d ngày trước';
}

String formatClock(DateTime dt) => DateFormat('HH:mm').format(dt);

/// Duration of a live room: `01:23:45` or `23:45`.
String formatElapsed(DateTime? startedAt) {
  if (startedAt == null) return '00:00';
  var d = DateTime.now().difference(startedAt);
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
}

/// Trims + validates a username (`a-z0-9_.`, 3..24).
String? validateUsername(String? v) {
  final s = (v ?? '').trim();
  if (s.length < 3) return 'Tên người dùng phải có ít nhất 3 ký tự';
  if (s.length > 24) return 'Tên người dùng tối đa 24 ký tự';
  if (!RegExp(r'^[a-zA-Z0-9_.]+$').hasMatch(s)) {
    return 'Chỉ dùng chữ không dấu, số, dấu chấm và gạch dưới';
  }
  return null;
}

String? validateDisplayName(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Vui lòng nhập tên hiển thị';
  if (s.length > 32) return 'Tên hiển thị tối đa 32 ký tự';
  return null;
}

String? validateRoomTitle(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Vui lòng nhập tên phòng';
  if (s.length > 60) return 'Tên phòng tối đa 60 ký tự';
  return null;
}
