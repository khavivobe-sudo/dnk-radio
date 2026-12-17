import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/security/app_integrity.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Top-up flow (`v8.0.0`): Direct MB Bank VietQR (`030903030309` · `NGUYEN DU NU KHA`)
/// with 1,000 VNĐ = 1 Kim Cương rate, real-time `api.sieuthicode.vn` auto-credit polling,
/// and clear legal non-gambling transparency disclaimer.
class TopupPage extends StatefulWidget {
  const TopupPage({super.key, this.packageId});

  final String? packageId;

  @override
  State<TopupPage> createState() => _TopupPageState();
}

class _TopupPageState extends State<TopupPage> {
  List<TopupPackage> _packages = const [];
  String? _selectedId;
  bool _useCustomAmount = false;
  final TextEditingController _customCtrl = TextEditingController();

  bool _demoTopupEnabled = false;
  String _bankName = 'MB Bank (Ngân hàng Quân Đội)';
  String _bankAccount = '030903030309';
  String _bankHolder = 'NGUYEN DU NU KHA';
  String _legalDisclaimer =
      'Tuyên bố miễn trừ & Minh bạch pháp lý: DNK Radio là nền tảng giao lưu Radio giải trí & mạng xã hội, TUYỆT ĐỐI KHÔNG tích hợp cá cược hay cờ bạc. Kim Cương dùng để ủng hộ tinh thần DJ/Idol yêu thích. Mức chiết khấu 10% (phòng từ 60 💎) và 30% (khi thu hồi vật phẩm) là phí vận hành hệ thống.';

  bool _loading = true;
  bool _submitting = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (packages, options) = await (
        context.api.topupPackages(),
        context.api.walletTopupOptions().catchError((_) => const <String, dynamic>{}),
      ).wait;
      if (!mounted) return;
      final demoEnabled = options['demoTopupEnabled'] == true;
      final bank = options['bank'] is Map ? options['bank'] as Map : const {};
      setState(() {
        _packages = packages;
        _demoTopupEnabled = demoEnabled;
        if ('${bank['bankName'] ?? ''}'.isNotEmpty) _bankName = '${bank['bankName']}';
        if ('${bank['accountNumber'] ?? ''}'.isNotEmpty) _bankAccount = '${bank['accountNumber']}';
        if ('${bank['accountName'] ?? ''}'.isNotEmpty) _bankHolder = '${bank['accountName']}';
        final disc = '${options['legalDisclaimer'] ?? ''}'.trim();
        if (disc.isNotEmpty) _legalDisclaimer = disc;
        _selectedId = widget.packageId != null && packages.any((p) => p.id == widget.packageId)
            ? widget.packageId
            : (packages.length >= 3 ? packages[2].id : (packages.isNotEmpty ? packages.first.id : null));
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
  }

  TopupPackage? get _selected {
    if (_useCustomAmount) return null;
    final id = _selectedId;
    if (id == null) return null;
    for (final p in _packages) {
      if (p.id == id) return p;
    }
    return null;
  }

  int get _effectiveAmountVnd {
    if (_useCustomAmount) {
      final digits = _customCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
      return int.tryParse(digits) ?? 0;
    }
    return _selected?.priceVnd ?? 0;
  }

  int get _effectiveDiamonds => _effectiveAmountVnd ~/ 1000;

  Future<bool> _ensureRuntimeIntegrityForTopup() async {
    final report = await AppIntegrity.check();
    if (!report.blockSensitiveActions) return true;
    if (mounted) {
      showSnack(context, report.userSafeMessage, isError: true);
    }
    return false;
  }

  Future<void> _submitMbBank() async {
    if (!await _ensureRuntimeIntegrityForTopup() || !mounted) return;
    final amountVnd = _effectiveAmountVnd;
    if (_useCustomAmount) {
      if (amountVnd < 10000 || amountVnd > 50000000) {
        showSnack(context, 'Số tiền nạp phải từ 10.000đ đến 50.000.000đ.', isError: true);
        return;
      }
      if (amountVnd % 1000 != 0) {
        showSnack(context, 'Số tiền nạp phải là bội số của 1.000đ (1.000đ = 1 Kim Cương).', isError: true);
        return;
      }
    } else if (_selected == null) {
      showSnack(context, 'Vui lòng chọn một gói Kim Cương.', isError: true);
      return;
    }

    if (_submitting) return;
    Haptics.impact();
    setState(() => _submitting = true);
    try {
      final key = 'mb-${DateTime.now().microsecondsSinceEpoch}';
      final created = await context.api.createMbBankOrder(
        packageId: _useCustomAmount ? null : _selected!.id,
        amountVnd: _useCustomAmount ? amountVnd : null,
        idempotencyKey: key,
      );
      if (!mounted) return;
      final orderMap = created['order'] is Map
          ? (created['order'] as Map).map((k, v) => MapEntry('$k', v))
          : <String, dynamic>{};
      final order = TopupOrder.fromJson(orderMap);
      final qrUrl = '${created['qrUrl'] ?? order.paymentUrl ?? ''}';
      final transferCode = '${created['transferCode'] ?? order.transferCode ?? ''}';
      final bank = created['bank'] is Map ? created['bank'] as Map : const {};

      final completed = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        isDismissible: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _MbVietQrSheet(
          orderId: order.id,
          amountVnd: order.amountVnd,
          expectedDiamonds: order.diamonds,
          transferCode: transferCode,
          qrUrl: qrUrl,
          bankName: '${bank['bankName'] ?? _bankName}',
          accountNumber: '${bank['accountNumber'] ?? _bankAccount}',
          accountName: '${bank['accountName'] ?? _bankHolder}',
        ),
      );
      if (!mounted) return;
      if (completed != null && completed['completed'] == true) {
        await context.read<AuthState>().refreshUser();
        if (!mounted) return;
        final credited = (completed['creditedDiamonds'] as num?)?.toInt() ?? order.diamonds;
        final balance = (completed['balance'] as num?)?.toInt() ?? 0;
        await _showSuccess(credited, balance);
        if (mounted) Navigator.of(context).pop(true);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } catch (e) {
      if (!mounted) return;
      showSnack(context, 'Không tạo được mã VietQR. Vui lòng thử lại.', isError: true);
      debugPrint('mb-order failed: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitDemo() async {
    if (!await _ensureRuntimeIntegrityForTopup() || !mounted) return;
    final pkg = _selected;
    if (pkg == null || _submitting) return;
    Haptics.impact();
    setState(() => _submitting = true);
    try {
      final result = await context.api.topup(packageId: pkg.id, method: 'demo');
      if (!mounted) return;
      await context.read<AuthState>().refreshUser();
      if (!mounted) return;
      await _showSuccess(result.order.diamonds, result.balance);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showSuccess(int creditedDiamonds, int newBalance) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          side: const BorderSide(color: DnkColors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.4, end: 1),
                duration: const Duration(milliseconds: 520),
                curve: Curves.elasticOut,
                builder: (_, value, child) => Transform.scale(scale: value, child: child),
                child: Container(
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: DnkColors.goldGradient,
                    boxShadow: [
                      BoxShadow(
                        color: DnkColors.gold.withValues(alpha: 0.35),
                        blurRadius: 26,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.check_rounded, size: 40, color: DnkColors.textOnGold),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Nạp Kim Cương thành công!',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '+${formatThousands(creditedDiamonds)} Kim Cương 💎',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Số dư hiện tại: ${formatThousands(newBalance)} Kim Cương',
                style: const TextStyle(fontSize: 12, color: DnkColors.textTertiary),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: 'Hoàn tất',
                  height: 44,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthState>().user;
    final amountVnd = _effectiveAmountVnd;
    final diamonds = _effectiveDiamonds;

    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Nạp Kim Cương · MB Bank')),
      body: _loading
          ? const _TopupSkeleton()
          : _error != null
              ? ErrorPane(error: _error!, onRetry: _load)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, DnkSpacing.sm, DnkSpacing.lg, 32),
                  children: [
                    // Current balance + transparent 1k = 1 diamond badge
                    AnimatedGradientBorder(
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      strokeWidth: 1,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: DnkColors.surface2,
                          borderRadius: BorderRadius.circular(DnkRadius.md),
                          border: Border.all(color: DnkColors.borderSoft),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.diamond_rounded, size: 18, color: DnkColors.goldBright),
                            const SizedBox(width: 8),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Số dư hiện tại',
                                  style: TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                                ),
                                Text(
                                  'Quy đổi chuẩn: 1.000 VNĐ = 1 Kim Cương',
                                  style: TextStyle(fontSize: 10, color: DnkColors.goldBright, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                            const Spacer(),
                            if (user?.isUnlimitedDiamonds ?? false)
                              const Text(
                                '∞',
                                style: TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: DnkColors.goldBright,
                                ),
                              )
                            else
                              CountUpText(
                                value: user?.diamonds ?? 0,
                                formatter: formatThousands,
                                style: const TextStyle(
                                  fontFamily: 'BeVietnamPro',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: DnkColors.goldBright,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // MB Bank direct gateway banner
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF132245).withValues(alpha: 0.9),
                            DnkColors.surface2,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(DnkRadius.md),
                        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1D4ED8).withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF60A5FA).withValues(alpha: 0.5)),
                            ),
                            child: const Icon(Icons.qr_code_2_rounded, color: Color(0xFF93C5FD), size: 22),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Chuyển khoản tự động · $_bankName',
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: DnkColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'STK: $_bankAccount · $_bankHolder · Cộng ví tự động 24/7',
                                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    const FieldLabel('Chọn nhanh gói Kim Cương (1.000đ = 1 💎)'),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.48,
                      ),
                      itemCount: _packages.length,
                      itemBuilder: (context, index) {
                        final package = _packages[index];
                        final selected = !_useCustomAmount && package.id == _selectedId;
                        return FadeSlideIn(
                          index: index,
                          child: _SelectablePackage(
                            package: package,
                            selected: selected,
                            onTap: () {
                              Haptics.tap();
                              setState(() {
                                _useCustomAmount = false;
                                _selectedId = package.id;
                              });
                            },
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Custom VND amount entry
                    const FieldLabel('Hoặc nhập số tiền tuỳ chọn (VNĐ)'),
                    TextField(
                      controller: _customCtrl,
                      keyboardType: TextInputType.number,
                      onTap: () => setState(() => _useCustomAmount = true),
                      onChanged: (_) => setState(() => _useCustomAmount = true),
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'VD: 150000 (tối thiểu 10.000đ, bội số 1.000đ)',
                        prefixIcon: const Icon(Icons.payments_outlined, color: DnkColors.gold, size: 19),
                        suffixText: _useCustomAmount && diamonds > 0 ? '= ${formatThousands(diamonds)} 💎' : null,
                        suffixStyle: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: DnkColors.goldBright,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    GoldShimmer(
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      opacity: 0.24,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(DnkRadius.md),
                          gradient: const LinearGradient(colors: [Color(0x1AD4A24C), Color(0x00000000)]),
                          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Tổng thanh toán VietQR',
                                  style: TextStyle(fontSize: 12, color: DnkColors.textSecondary),
                                ),
                                Text(
                                  diamonds > 0 ? 'Nhận ngay ${formatThousands(diamonds)} Kim Cương 💎' : 'Chọn mệnh giá nạp',
                                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textTertiary),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Text(
                              amountVnd > 0 ? formatVnd(amountVnd) : '—',
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    PrimaryButton(
                      label: diamonds > 0
                          ? 'Lấy mã QR MB Bank (${formatVnd(amountVnd)})'
                          : 'Chọn mệnh giá để nạp',
                      icon: Icons.qr_code_scanner_rounded,
                      loading: _submitting,
                      onPressed: amountVnd >= 10000 && !_submitting ? _submitMbBank : null,
                    ),

                    if (_demoTopupEnabled && _selected != null) ...[
                      const SizedBox(height: 10),
                      SecondaryButton(
                        label: 'Nạp thử nghiệm nội bộ (${formatThousands(_selected!.total)} 💎)',
                        icon: Icons.bolt_rounded,
                        onPressed: _submitting ? null : _submitDemo,
                      ),
                    ],

                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: DnkColors.surface2.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(DnkRadius.md),
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.verified_user_outlined, size: 16, color: DnkColors.gold),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _legalDisclaimer,
                              style: const TextStyle(
                                fontSize: 10.5,
                                height: 1.5,
                                color: DnkColors.textTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// Interactive VietQR Sheet with auto-polling every 6 seconds + 1-tap copy fields.
class _MbVietQrSheet extends StatefulWidget {
  const _MbVietQrSheet({
    required this.orderId,
    required this.amountVnd,
    required this.expectedDiamonds,
    required this.transferCode,
    required this.qrUrl,
    required this.bankName,
    required this.accountNumber,
    required this.accountName,
  });

  final String orderId;
  final int amountVnd;
  final int expectedDiamonds;
  final String transferCode;
  final String qrUrl;
  final String bankName;
  final String accountNumber;
  final String accountName;

  @override
  State<_MbVietQrSheet> createState() => _MbVietQrSheetState();
}

class _MbVietQrSheetState extends State<_MbVietQrSheet> {
  Timer? _pollTimer;
  StreamSubscription<Map<String, dynamic>>? _walletSub;
  bool _checking = false;
  String _statusText = 'Đang chờ giao dịch chuyển khoản MB Bank…';

  @override
  void initState() {
    super.initState();
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) => _check(silent: true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _walletSub = context.sock.onMap('wallet:update').listen((payload) {
        if (!mounted) return;
        final orderId = '${payload['orderId'] ?? ''}'.trim();
        final transferCode = '${payload['transferCode'] ?? ''}'.trim();
        if (orderId == widget.orderId ||
            (transferCode.isNotEmpty && transferCode == widget.transferCode)) {
          _pollTimer?.cancel();
          Navigator.of(context).pop(<String, dynamic>{
            'completed': true,
            'creditedDiamonds':
                (payload['creditedDiamonds'] as num?)?.toInt() ??
                widget.expectedDiamonds,
            'balance': (payload['diamonds'] as num?)?.toInt() ?? 0,
          });
        } else {
          unawaited(_check(silent: true));
        }
      });
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    unawaited(_walletSub?.cancel() ?? Future<void>.value());
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    if (_checking || !mounted) return;
    setState(() => _checking = true);
    try {
      final res = await context.api.checkMbBankOrder(widget.orderId);
      if (!mounted) return;
      final order = res['order'] is Map ? res['order'] as Map : const {};
      final status = '${order['status'] ?? 'pending'}';
      if (status == 'completed') {
        _pollTimer?.cancel();
        Navigator.of(context).pop(<String, dynamic>{
          'completed': true,
          'creditedDiamonds': order['creditedDiamonds'] ?? order['diamonds'] ?? widget.expectedDiamonds,
          'balance': res['balance'] ?? 0,
        });
        return;
      }
      setState(() {
        _statusText = silent
            ? 'Đang tự động kiểm tra sao kê MB Bank mỗi 6 giây…'
            : 'Chưa thấy giao dịch mới — hãy đợi 5–15 giây sau khi chuyển khoản rồi bấm kiểm tra lại.';
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        showSnack(context, e is ApiException ? e.friendly : 'Không kiểm tra được trạng thái đơn.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    Haptics.tap();
    showSnack(context, 'Đã sao chép $label: $value');
  }

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.90),
      decoration: const BoxDecoration(
        color: DnkColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: DnkColors.border)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 14, 20, safeBottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: DnkColors.border, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.qr_code_2_rounded, color: DnkColors.goldBright, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Quét mã VietQR MB Bank',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: DnkColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: DnkColors.textTertiary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: DnkColors.gold.withValues(alpha: 0.22), blurRadius: 20),
                ],
              ),
              child: widget.qrUrl.isNotEmpty
                  ? Image.network(
                      widget.qrUrl,
                      width: 220,
                      height: 220,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 220,
                        height: 220,
                        child: Center(
                          child: Text(
                            'Chuyển khoản thủ công theo thông tin bên dưới',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.black87, fontSize: 12),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox(width: 220, height: 120),
            ),
            const SizedBox(height: 14),
            _infoRow('Ngân hàng', widget.bankName),
            _infoRow(
              'Số tài khoản',
              widget.accountNumber,
              copyValue: widget.accountNumber,
            ),
            _infoRow('Chủ tài khoản', widget.accountName),
            _infoRow(
              'Số tiền',
              '${formatVnd(widget.amountVnd)} (${formatThousands(widget.expectedDiamonds)} 💎)',
              copyValue: '${widget.amountVnd}',
              highlight: true,
            ),
            _infoRow(
              'Nội dung CK (Bắt buộc)',
              widget.transferCode,
              copyValue: widget.transferCode,
              highlight: true,
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: DnkColors.gold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  if (_checking)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: DnkColors.goldBright),
                    )
                  else
                    const Icon(Icons.sync_rounded, size: 15, color: DnkColors.goldBright),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusText,
                      style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PrimaryButton(
              label: 'Tôi đã chuyển khoản · Kiểm tra ngay',
              icon: Icons.verified_rounded,
              loading: _checking,
              onPressed: _checking ? null : () => _check(silent: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value, {String? copyValue, bool highlight = false}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: highlight ? DnkColors.gold.withValues(alpha: 0.08) : DnkColors.surface2,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: highlight ? DnkColors.gold.withValues(alpha: 0.4) : DnkColors.borderSoft,
        ),
      ),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: DnkColors.textTertiary)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: highlight ? 13 : 12,
                fontWeight: FontWeight.w800,
                color: highlight ? DnkColors.goldBright : DnkColors.textPrimary,
              ),
            ),
          ),
          if (copyValue != null) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => _copy(label, copyValue),
              child: const Icon(Icons.copy_rounded, size: 15, color: DnkColors.goldBright),
            ),
          ],
        ],
      ),
    );
  }
}

class _TopupSkeleton extends StatelessWidget {
  const _TopupSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(DnkSpacing.lg, DnkSpacing.sm, DnkSpacing.lg, 30),
      children: const [
        ShimmerBox(height: 52, radius: DnkRadius.md),
        SizedBox(height: 16),
        ShimmerBox(height: 64, radius: DnkRadius.md),
        SizedBox(height: 18),
        SkeletonStatGrid(count: 6, aspectRatio: 1.48),
      ],
    );
  }
}

class _SelectablePackage extends StatelessWidget {
  const _SelectablePackage({
    required this.package,
    required this.selected,
    required this.onTap,
  });

  final TopupPackage package;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.97,
      child: AnimatedContainer(
        duration: DnkDurations.fast,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: selected ? const Color(0x1AD4A24C) : DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.md),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
            width: selected ? 1.4 : 1,
          ),
          boxShadow: selected
              ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.16), blurRadius: 14)]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.diamond_rounded,
                  size: 16,
                  color: selected ? DnkColors.goldBright : DnkColors.gold,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '${formatThousands(package.total)} 💎',
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: selected ? DnkColors.goldBright : DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(Icons.check_circle_rounded, size: 15, color: DnkColors.gold),
              ],
            ),
            const Spacer(),
            if (package.badge != null && package.badge!.isNotEmpty)
              Text(
                package.badge!,
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
              ),
            Text(
              package.priceLabel.isNotEmpty ? package.priceLabel : formatVnd(package.priceVnd),
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
