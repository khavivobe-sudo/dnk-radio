import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../app_services.dart';
import '../config/app_config.dart';
import '../config/server_config.dart';
import '../theme/app_colors.dart';
import 'brand.dart';
import 'common.dart';

/// Lets a tester point the installed app at any backend (LAN IP, VPS, staging)
/// without rebuilding. Reachable from the login screen.
class ServerSettingsSheet extends StatefulWidget {
  const ServerSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    if (!ServerConfig.allowsCustomEndpoints) {
      return Future<void>.value();
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (_) => const ServerSettingsSheet(),
    );
  }

  @override
  State<ServerSettingsSheet> createState() => _ServerSettingsSheetState();
}

class _ServerSettingsSheetState extends State<ServerSettingsSheet> {
  late final TextEditingController _api =
      TextEditingController(text: ServerConfig.apiBaseUrl);
  late final TextEditingController _ws =
      TextEditingController(text: ServerConfig.wsUrl);

  bool _saving = false;
  String? _error;
  String? _ok;

  @override
  void dispose() {
    _api.dispose();
    _ws.dispose();
    super.dispose();
  }

  void _syncWsFromApi() {
    final suggested = ServerConfig.suggestWsFrom(_api.text);
    setState(() => _ws.text = suggested);
  }

  Future<void> _save({bool testConnection = true}) async {
    Haptics.tap();
    setState(() {
      _saving = true;
      _error = null;
      _ok = null;
    });

    final err = await ServerConfig.save(apiBaseUrl: _api.text, wsUrl: _ws.text);
    if (err != null) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = err;
        });
      }
      return;
    }

    // Apply immediately to the live clients.
    if (!mounted) return;
    final services = context.dnk;
    services.api.baseUrl = ServerConfig.apiBaseUrl;
    services.api.clearSession();
    services.socket.disconnect();

    if (!testConnection) {
      if (mounted) {
        setState(() {
          _saving = false;
          _ok = 'Đã lưu. Ứng dụng sẽ kết nối tới máy chủ mới.';
        });
      }
      return;
    }

    try {
      final health = await services.api.health();
      final ok = health['ok'] == true;
      if (!mounted) return;
      setState(() {
        _saving = false;
        _ok = ok
            ? 'Kết nối thành công! Máy chủ: ${health['version'] ?? '?'} · CSDL: ${health['db'] ?? '?'}'
            : 'Máy chủ phản hồi nhưng không ở trạng thái sẵn sàng.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Không kết nối được: ${e.friendly} Kiểm tra IP/port, firewall và đảm bảo '
            'điện thoại cùng mạng Wi-Fi với máy chủ.';
      });
    }
  }

  Future<void> _reset() async {
    await ServerConfig.reset();
    if (!mounted) return;
    setState(() {
      _api.text = ServerConfig.apiBaseUrl;
      _ws.text = ServerConfig.wsUrl;
      _ok = 'Đã khôi phục cấu hình mặc định.';
      _error = null;
    });
    final services = context.dnk;
    services.api.baseUrl = ServerConfig.apiBaseUrl;
    services.socket.disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: DnkColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Row(
              children: [
                Icon(Icons.dns_rounded, color: DnkColors.gold, size: 20),
                SizedBox(width: 8),
                Text(
                  'Cấu hình máy chủ',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: DnkColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Nhập địa chỉ backend DNK Radio. Trên điện thoại thật, KHÔNG dùng '
              'localhost — hãy dùng IP LAN của máy tính (ví dụ 192.168.1.10:8080) '
              'hoặc domain máy chủ của bạn.',
              style: TextStyle(fontSize: 12.5, height: 1.45, color: DnkColors.textTertiary),
            ),
            const SizedBox(height: 18),
            DnkTextField(
              controller: _api,
              label: 'API URL (REST)',
              hint: 'http://192.168.1.10:8080',
              icon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            DnkTextField(
              controller: _ws,
              label: 'WebSocket URL',
              hint: 'ws://192.168.1.10:8080/rt',
              icon: Icons.wifi_tethering_rounded,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _syncWsFromApi,
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                  label: const Text('Tự suy ra WS', style: TextStyle(fontSize: 12.5)),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _reset,
                  child: const Text('Mặc định', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DnkColors.danger.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  border: Border.all(color: DnkColors.danger.withValues(alpha: 0.4)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 16, color: DnkColors.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(fontSize: 12, height: 1.45, color: DnkColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_ok != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DnkColors.success.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(DnkRadius.sm),
                  border: Border.all(color: DnkColors.success.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded, size: 16, color: DnkColors.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _ok!,
                        style: const TextStyle(fontSize: 12, height: 1.45, color: DnkColors.success),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            PrimaryButton(
              label: 'Lưu & kiểm tra kết nối',
              icon: Icons.wifi_find_rounded,
              loading: _saving,
              onPressed: _saving ? null : () => _save(),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const OrnamentDivider(width: 60, opacity: 0.4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'v${AppConfig.version}',
                    style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                  ),
                ),
                const OrnamentDivider(width: 60, opacity: 0.4),
              ],
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Tuỳ chọn dành cho kỹ thuật / QA',
                style: TextStyle(
                  fontSize: 10,
                  color: DnkColors.textTertiary.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
