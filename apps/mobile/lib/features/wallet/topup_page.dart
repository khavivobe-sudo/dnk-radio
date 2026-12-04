import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';

/// Top-up flow: choose a package, choose a payment method, confirm, celebrate.
class TopupPage extends StatefulWidget {
  const TopupPage({super.key, this.packageId});

  final String? packageId;

  @override
  State<TopupPage> createState() => _TopupPageState();
}

class _TopupPageState extends State<TopupPage> {
  List<TopupPackage> _packages = const [];
  String? _selectedId;
  bool _demoTopupEnabled = false;
  String _method = 'vnpay';
  bool _loading = true;
  bool _submitting = false;
  Object? _error;

  static const Map<String, ({String label, String sub, IconData icon})>
  _allMethods = {
    'demo': (
      label: 'Ví DNK (Thử nghiệm)',
      sub: 'Cộng kim cương ngay (chỉ môi trường thử nghiệm)',
      icon: Icons.bolt_rounded,
    ),
    'vnpay': (
      label: 'VNPay',
      sub: 'Thanh toán qua cổng VNPay',
      icon: Icons.account_balance_outlined,
    ),
    'momo': (
      label: 'MoMo',
      sub: 'Thanh toán qua ví MoMo',
      icon: Icons.wallet_rounded,
    ),
  };

  Map<String, ({String label, String sub, IconData icon})> get _methods => {
    for (final entry in _allMethods.entries)
      if (entry.key != 'demo' || _demoTopupEnabled) entry.key: entry.value,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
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
        context.api
            .walletTopupOptions()
            .catchError((_) => const <String, dynamic>{}),
      ).wait;
      if (!mounted) return;
      final demoEnabled = options['demoTopupEnabled'] == true;
      setState(() {
        _packages = packages;
        _demoTopupEnabled = demoEnabled;
        if (!demoEnabled && _method == 'demo') {
          _method = 'vnpay';
        }
        _selectedId =
            widget.packageId != null &&
                packages.any((p) => p.id == widget.packageId)
            ? widget.packageId
            : (packages.isNotEmpty ? packages.first.id : null);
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
    final id = _selectedId;
    if (id == null) return null;
    for (final p in _packages) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _pickMethod() async {
    Haptics.tap();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DnkColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(DnkRadius.xl)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Phương thức thanh toán',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
            ),
            for (final entry in _methods.entries)
              ListTile(
                leading: Icon(
                  entry.value.icon,
                  size: 21,
                  color: entry.key == _method
                      ? DnkColors.goldBright
                      : DnkColors.textSecondary,
                ),
                title: Text(
                  entry.value.label,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 14,
                    fontWeight: entry.key == _method
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: entry.key == _method
                        ? DnkColors.goldBright
                        : DnkColors.textPrimary,
                  ),
                ),
                subtitle: Text(
                  entry.value.sub,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
                trailing: entry.key == _method
                    ? const Icon(
                        Icons.check_circle_rounded,
                        size: 19,
                        color: DnkColors.gold,
                      )
                    : null,
                onTap: () => Navigator.of(ctx).pop(entry.key),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _method = picked);
  }

  Future<void> _submit() async {
    final package = _selected;
    if (package == null) {
      showSnack(context, 'Vui lòng chọn một gói kim cương.', isError: true);
      return;
    }
    if (_method == 'demo' && !_demoTopupEnabled) {
      showSnack(
        context,
        'Thanh toán qua cửa hàng ứng dụng đang được hoàn thiện.',
        isError: true,
      );
      return;
    }
    if (_submitting) return;
    Haptics.impact();
    setState(() => _submitting = true);
    try {
      final result = await context.api.topup(
        packageId: package.id,
        method: _method,
      );
      if (!mounted) return;
      await context.read<AuthState>().refreshUser();
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (result.order.isCompleted) {
        await _showSuccess(result, package);
      } else {
        await _showPending(result, package);
      }
      if (navigator.mounted) navigator.pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'DEMO_TOPUP_DISABLED') {
        setState(() {
          _demoTopupEnabled = false;
          if (_method == 'demo') _method = 'vnpay';
        });
        showSnack(
          context,
          'Thanh toán qua cửa hàng ứng dụng đang được hoàn thiện.',
          isError: true,
        );
        return;
      }
      showSnack(context, e.friendly, isError: true);
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        'Không thực hiện được giao dịch. Vui lòng thử lại.',
        isError: true,
      );
      debugPrint('topup failed: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showSuccess(TopupResult result, TopupPackage package) {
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
                builder: (_, value, child) =>
                    Transform.scale(scale: value, child: child),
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
                  child: const Icon(
                    Icons.check_rounded,
                    size: 40,
                    color: DnkColors.textOnGold,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Nạp kim cương thành công',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '+${formatThousands(result.order.diamonds)} kim cương',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: DnkColors.goldBright,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Số dư mới: ${formatThousands(result.balance)} kim cương',
                style: const TextStyle(
                  fontSize: 12,
                  color: DnkColors.textTertiary,
                ),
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

  Future<void> _showPending(TopupResult result, TopupPackage package) {
    final paymentUrl = result.order.paymentUrl ?? '';
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          side: const BorderSide(color: DnkColors.border),
        ),
        title: const Text('Đơn hàng đang chờ thanh toán'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gói ${package.name} · ${formatVnd(package.priceVnd)}. '
              'Kim cương sẽ được cộng sau khi thanh toán hoàn tất.',
              style: const TextStyle(fontSize: 13, height: 1.55),
            ),
            if (paymentUrl.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                paymentUrl,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (paymentUrl.isNotEmpty) {
                Clipboard.setData(ClipboardData(text: paymentUrl));
                showSnack(ctx, 'Đã sao chép liên kết thanh toán');
              }
            },
            child: const Text('Sao chép liên kết'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthState>().user;
    final selected = _selected;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Nạp kim cương')),
      body: _loading
          ? const _TopupSkeleton()
          : _error != null
          ? ErrorPane(error: _error!, onRetry: _load)
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                DnkSpacing.lg,
                DnkSpacing.sm,
                DnkSpacing.lg,
                30,
              ),
              children: [
                AnimatedGradientBorder(
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  strokeWidth: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(color: DnkColors.borderSoft),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.diamond_rounded,
                          size: 18,
                          color: DnkColors.goldBright,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Số dư hiện tại',
                          style: TextStyle(
                            fontSize: 12,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        if (user?.isUnlimitedDiamonds ?? false)
                          const PulseScale(
                            child: Text(
                              '∞',
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          )
                        else
                          CountUpText(
                            value: user?.diamonds ?? 0,
                            formatter: formatThousands,
                            style: const TextStyle(
                              fontFamily: 'BeVietnamPro',
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: DnkColors.goldBright,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const FieldLabel('Chọn gói kim cương'),
                if (_packages.isEmpty)
                  const EmptyState(
                    icon: Icons.card_giftcard_rounded,
                    title: 'Chưa có gói nạp nào được mở bán',
                    message: 'Ban quản trị chưa mở bán gói kim cương. Vui lòng quay lại sau.',
                    compact: true,
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.34,
                        ),
                    itemCount: _packages.length,
                    itemBuilder: (context, index) {
                      final package = _packages[index];
                      final selected = package.id == _selectedId;
                      return FadeSlideIn(
                        index: index,
                        child: _SelectablePackage(
                          package: package,
                          selected: selected,
                          onTap: () {
                            Haptics.tap();
                            setState(() => _selectedId = package.id);
                          },
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 20),
                if (!_demoTopupEnabled) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: DnkColors.surface2,
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: DnkColors.goldBright,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Thanh toán qua cửa hàng ứng dụng đang được hoàn thiện. Bạn có thể chọn cổng thanh toán trực tuyến bên dưới hoặc quay lại sau.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.45,
                              color: DnkColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const FieldLabel('Phương thức thanh toán'),
                Material(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  child: InkWell(
                    onTap: _pickMethod,
                    borderRadius: BorderRadius.circular(DnkRadius.md),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(DnkRadius.md),
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            (_methods[_method] ?? _methods.values.first).icon,
                            size: 19,
                            color: DnkColors.gold,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (_methods[_method] ?? _methods.values.first).label,
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: DnkColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  (_methods[_method] ?? _methods.values.first).sub,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: DnkColors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.unfold_more_rounded,
                            size: 18,
                            color: DnkColors.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                GoldShimmer(
                  borderRadius: BorderRadius.circular(DnkRadius.md),
                  opacity: 0.26,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(DnkRadius.md),
                      gradient: const LinearGradient(
                        colors: [Color(0x1AD4A24C), Color(0x00000000)],
                      ),
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Text(
                          'Tổng thanh toán',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: DnkColors.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          selected == null ? '—' : formatVnd(selected.priceVnd),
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
                PrimaryButton(
                  label: selected == null
                      ? 'Chọn gói để nạp'
                      : 'Nạp ${formatThousands(selected.total)} kim cương',
                  icon: Icons.bolt_rounded,
                  loading: _submitting,
                  onPressed: selected == null || _submitting ? null : _submit,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Giao dịch được xử lý an toàn. Kim cương đã nạp không thể hoàn trả '
                  'theo quy định về vật phẩm ảo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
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
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.sm,
        DnkSpacing.lg,
        30,
      ),
      children: const [
        ShimmerBox(height: 44, radius: DnkRadius.md),
        SizedBox(height: 18),
        ShimmerBox(width: 150, height: 12),
        SizedBox(height: 10),
        SkeletonStatGrid(count: 4, aspectRatio: 1.34),
        SizedBox(height: 20),
        ShimmerBox(width: 140, height: 12),
        SizedBox(height: 10),
        ShimmerBox(height: 56, radius: DnkRadius.md),
        SizedBox(height: 24),
        ShimmerBox(height: 50, radius: DnkRadius.md),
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
          color: selected ? const Color(0x14D4A24C) : DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.md),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
            width: selected ? 1.4 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.16),
                    blurRadius: 14,
                  ),
                ]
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
                  child: CountUpText(
                    value: package.total,
                    formatter: formatThousands,
                    duration: const Duration(milliseconds: 700),
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? DnkColors.goldBright
                          : DnkColors.textPrimary,
                    ),
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 15,
                    color: DnkColors.gold,
                  ),
              ],
            ),
            const Spacer(),
            Text(
              package.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                color: DnkColors.textTertiary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              package.priceLabel.isNotEmpty
                  ? package.priceLabel
                  : formatVnd(package.priceVnd),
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
