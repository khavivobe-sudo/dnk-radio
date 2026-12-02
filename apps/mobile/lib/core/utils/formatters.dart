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
