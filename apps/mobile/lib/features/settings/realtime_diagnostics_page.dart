import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/socket_client.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';

/// Live socket health: RTT, jitter, clock offset and event throughput.
///
/// This is deliberately a real measurement tool, not a mock: it pings the same
/// `/rt` namespace the live room and DMs use, and counts actual contract events.
class RealtimeDiagnosticsPage extends StatefulWidget {
  const RealtimeDiagnosticsPage({super.key});

  @override
  State<RealtimeDiagnosticsPage> createState() => _RealtimeDiagnosticsPageState();
}

class _RealtimeDiagnosticsPageState extends State<RealtimeDiagnosticsPage> {
  final List<int> _rtts = [];
  final Map<int, int> _pending = {};
  final List<DateTime> _events = [];
  final List<StreamSubscription<dynamic>> _subs = [];

  SocketStatus _status = SocketStatus.disconnected;
  int _seq = 0;
  int? _lastRtt;
  DateTime? _lastPong;
  DateTime? _lastPing;
  Timer? _pingTimer;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final socket = context.sock;
    _status = socket.status;
    _subs.add(socket.statusStream.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
    }));
    _subs.add(socket.onMap('pong:app').listen(_onPong));
    for (final event in const ['gift:event', 'dm:message', 'user:presence', 'room:update']) {
      _subs.add(socket.on(event).listen((_) => _markEvent()));
    }
    _pingTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _ping());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ping());
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    _tick?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  void _ping() {
    if (!context.sock.isConnected) {
      context.sock.ensureConnected();
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    _seq++;
    _pending[now] = now;
    if (_pending.length > 12) _pending.remove(_pending.keys.first);
    _lastPing = DateTime.now();
    context.sock.emit('ping:app', {'t': now, 'seq': _seq});
  }

  void _onPong(Map<String, dynamic> payload) {
    final sent = (payload['t'] as num?)?.toInt();
    if (sent == null) return;
    final rtt = DateTime.now().millisecondsSinceEpoch - sent;
    _pending.remove(sent);
    if (!mounted || rtt < 0 || rtt > 30_000) return;
    setState(() {
      _lastRtt = rtt;
      _lastPong = DateTime.now();
      _rtts.add(rtt);
      if (_rtts.length > 20) _rtts.removeAt(0);
    });
    context.api.clock.applyServerTime((payload['serverTimeMs'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch);
  }

  void _markEvent() {
    _events.add(DateTime.now());
    if (_events.length > 200) _events.removeAt(0);
  }

  int get _avg {
    if (_rtts.isEmpty) return 0;
    return (_rtts.reduce((a, b) => a + b) / _rtts.length).round();
  }

  int get _min => _rtts.isEmpty ? 0 : _rtts.reduce((a, b) => a < b ? a : b);
  int get _max => _rtts.isEmpty ? 0 : _rtts.reduce((a, b) => a > b ? a : b);

  int get _jitter {
    if (_rtts.length < 2) return 0;
    var sum = 0;
    for (var i = 1; i < _rtts.length; i++) {
      sum += (_rtts[i] - _rtts[i - 1]).abs();
    }
    return (sum / (_rtts.length - 1)).round();
  }

  String get _quality {
    if (_lastRtt == null) return 'Đang đo';
    if (_lastRtt! < 80) return 'Xuất sắc';
    if (_lastRtt! < 180) return 'Rất tốt';
    if (_lastRtt! < 350) return 'Ổn định';
    return 'Yếu';
  }

  Color get _qualityColor {
    if (_lastRtt == null) return DnkColors.textTertiary;
    if (_lastRtt! < 80) return DnkColors.success;
    if (_lastRtt! < 180) return DnkColors.jade;
    if (_lastRtt! < 350) return DnkColors.warning;
    return DnkColors.danger;
  }

  String get _statusLabel => switch (_status) {
        SocketStatus.connected => 'Đã kết nối',
        SocketStatus.connecting => 'Đang kết nối',
        SocketStatus.reconnecting => 'Đang nối lại',
        SocketStatus.error => 'Lỗi kết nối',
        SocketStatus.disconnected => 'Mất kết nối',
      };

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final recentEvents = _events.where((at) => now.difference(at).inSeconds < 10).length;
    final offset = context.api.clock.offsetMs;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(
        title: const Text(
          'Chẩn đoán realtime',
          style: TextStyle(fontFamily: 'BeVietnamPro', fontWeight: FontWeight.w700, fontSize: 15),
        ),
        actions: [
          IconButton(
            onPressed: () {
              context.sock.ensureConnected();
              _ping();
            },
            tooltip: 'Đo lại',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          _bigCard(offset),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _metric('Trung bình', _avg == 0 ? '—' : '$_avg ms', Icons.speed_rounded, DnkColors.goldBright)),
              const SizedBox(width: 10),
              Expanded(child: _metric('Jitter', '$_jitter ms', Icons.graphic_eq_rounded, DnkColors.moon)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _metric('Thấp nhất', _min == 0 ? '—' : '$_min ms', Icons.south_rounded, DnkColors.success)),
              const SizedBox(width: 10),
              Expanded(child: _metric('Cao nhất', _max == 0 ? '—' : '$_max ms', Icons.north_rounded, DnkColors.warning)),
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'Luồng sự kiện', subtitle: 'Số event nhận trong 10 giây gần nhất', padding: EdgeInsets.zero),
          const SizedBox(height: 8),
          _row('Sự kiện / 10s', '$recentEvents'),
          _row('Tổng event đo được', '${_events.length}'),
          _row('Lần ping cuối', _lastPing == null ? '—' : '${now.difference(_lastPing!).inSeconds}s trước'),
          _row('Pong cuối', _lastPong == null ? '—' : '${now.difference(_lastPong!).inMilliseconds} ms trước'),
          const SizedBox(height: 18),
          _history(offset),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: DnkColors.surface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: const Text(
              'RTT được đo trực tiếp qua socket /rt (ping:app → pong:app). '
              'Jitter là độ lệch trung bình giữa các lần đo — càng thấp thì quà, tin nhắn và tín hiệu "đang nhập" càng mượt. '
              'Lệch đồng hồ được dùng để đồng bộ hiệu ứng quà giữa mọi máy.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10.5,
                height: 1.55,
                color: DnkColors.textTertiary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigCard(int offset) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF201826), DnkColors.ink2],
        ),
        border: Border.all(color: _qualityColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: CircularProgressIndicator(
                    value: _lastRtt == null ? 0 : (1 - (_lastRtt! / 500)).clamp(0.0, 1.0),
                    strokeWidth: 3,
                    backgroundColor: DnkColors.surface3,
                    valueColor: AlwaysStoppedAnimation<Color>(_qualityColor),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _lastRtt == null ? '—' : '$_lastRtt',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: _qualityColor,
                      ),
                    ),
                    const Text(
                      'ms',
                      style: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 9, color: DnkColors.textTertiary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _status == SocketStatus.connected ? DnkColors.success : DnkColors.danger,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _statusLabel,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  'Chất lượng: $_quality',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _qualityColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lệch đồng hồ ${offset >= 0 ? '+' : ''}$offset ms',
                  style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 10.5, color: DnkColors.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: DnkColors.surface.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 9.5, color: DnkColors.textTertiary),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 12, color: DnkColors.textSecondary),
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
        ),
      );

  Widget _history(int offset) {
    if (_rtts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '20 lần đo gần nhất', padding: EdgeInsets.zero),
        const SizedBox(height: 8),
        SizedBox(
          height: 54,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final rtt in _rtts)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: Container(
                      height: (8 + (rtt / 500) * 46).clamp(8.0, 54.0),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: rtt < 80
                            ? DnkColors.success.withValues(alpha: 0.65)
                            : rtt < 180
                                ? DnkColors.jade.withValues(alpha: 0.6)
                                : rtt < 350
                                    ? DnkColors.warning.withValues(alpha: 0.6)
                                    : DnkColors.danger.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Biểu đồ càng thấp càng tốt. Server lệch ${offset >= 0 ? '+' : ''}$offset ms so với máy.',
          style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 9.5, color: DnkColors.textTertiary),
        ),
      ],
    );
  }
}
