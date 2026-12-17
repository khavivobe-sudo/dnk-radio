import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/security/app_integrity.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/premium_motion.dart';
import '../../core/theme/day_phase.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/premium_list.dart';
import '../../core/widgets/skeletons.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import 'topup_page.dart';

/// Wallet: gold balance hero, quick top-up packages and transaction history.
class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);

  WalletInfo? _wallet;
  Map<String, dynamic>? _dualLedger;
  List<Map<String, dynamic>> _diamondCashouts = const [];
  List<TopupPackage> _packages = const [];
  List<Transaction> _transactions = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  StreamSubscription<Map<String, dynamic>>? _walletSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _walletSub = context.sock.onMap('wallet:update').listen((_) {
        if (mounted) unawaited(_load(silent: true));
      });
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    unawaited(_walletSub?.cancel() ?? Future<void>.value());
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final (wallet, packages, page, dual, diamondCashouts) = await (
        context.api.wallet(),
        context.api.topupPackages(),
        context.api.transactions(limit: 30),
        context.api
            .fetchDualLedgerSummary()
            .catchError((_) => <String, dynamic>{}),
        context.api
            .myDiamondCashouts()
            .catchError((_) => const <Map<String, dynamic>>[]),
      ).wait;
      if (!mounted) return;
      setState(() {
        _wallet = wallet;
        _packages = packages;
        _transactions = page.items;
        _dualLedger = dual.isEmpty ? _dualLedger : dual;
        _diamondCashouts = diamondCashouts;
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = null;
      });
      // Keep global AuthState diamond & VIP badge counters in lockstep with server wallet truth.
      final auth = context.read<AuthState>();
      final u = auth.user;
      if (u != null &&
          ((!wallet.isUnlimited && u.diamonds != wallet.diamonds) ||
              u.vipTier != wallet.vipTier ||
              u.vipRechargedDiamonds != wallet.vipRechargedDiamonds ||
              u.isVfxTestAccount != wallet.isVfxTestAccount)) {
        unawaited(
          auth.applyUser(
            u.copyWith(
              diamonds: wallet.isUnlimited ? u.diamonds : wallet.diamonds,
              vipTier: wallet.vipTier,
              vipRechargedDiamonds: wallet.vipRechargedDiamonds,
              isVfxTestAccount: wallet.isVfxTestAccount,
            ),
          ),
        );
      }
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

  Future<void> _loadMoreTransactions() async {
    if (_loadingMore || _cursor == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await context.api.transactions(cursor: _cursor, limit: 30);
      if (!mounted) return;
      setState(() {
        _transactions = [..._transactions, ...page.items];
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      showSnack(
        context,
        e is ApiException ? e.friendly : 'Không tải thêm được giao dịch.',
        isError: true,
      );
    }
  }

  Future<bool> _ensureRuntimeIntegrityForWallet() async {
    final report = await AppIntegrity.check();
    if (!report.blockSensitiveActions) return true;
    if (mounted) {
      showSnack(context, report.userSafeMessage, isError: true);
    }
    return false;
  }

  Future<void> _openTopup([String? packageId]) async {
    Haptics.tap();
    if (!await _ensureRuntimeIntegrityForWallet() || !mounted) return;
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => TopupPage(packageId: packageId)),
    );
    if (done == true && mounted) {
      await _load(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(title: const Text('Ví Kim Cương')),
      body: _loading
          ? const _WalletSkeleton()
          : _error != null && _wallet == null
          ? ErrorPane(error: _error!, onRetry: _load)
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    DnkSpacing.lg,
                    DnkSpacing.sm,
                    DnkSpacing.lg,
                    4,
                  ),
                  // The balance is the first thing a user looks at: it rises
                  // in instead of snapping, and the gold halo draws the eye.
                  child: DnkRise(
                    offset: 14,
                    scaleFrom: 0.97,
                    duration: const Duration(milliseconds: 420),
                    child: _balanceCard(_wallet ?? const WalletInfo()),
                  ),
                ),
                const SizedBox(height: 8),
                TabBar(
                  controller: _tabs,
                  indicatorSize: TabBarIndicatorSize.label,
                  dividerColor: Colors.transparent,
                  tabs: const [
                    Tab(text: 'Nạp MB Bank'),
                    Tab(text: 'Đổi thưởng / Rút'),
                    Tab(text: 'Lịch sử'),
                  ],
                ),
                const GoldHairline(opacity: 0.2),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _packagesTab(),
                      _djStarsCashoutTab(),
                      _historyTab(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _balanceCard(WalletInfo wallet) {
    return GoldShimmer(
      borderRadius: BorderRadius.circular(DnkRadius.lg),
      opacity: 0.34,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DnkRadius.lg),
          gradient: DnkColors.goldSheen,
          boxShadow: [
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: 0.24),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'SỐ DƯ KIM CƯƠNG',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                    color: DnkColors.textOnGold.withValues(alpha: 0.72),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.diamond_rounded,
                  size: 17,
                  color: DnkColors.textOnGold.withValues(alpha: 0.8),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (wallet.isUnlimited)
                  PulseScale(
                    child: Text(
                      '∞',
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 38,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        color: DnkColors.textOnGold,
                      ),
                    ),
                  )
                else
                  CountUpText(
                    value: wallet.diamonds,
                    formatter: formatThousands,
                    duration: const Duration(milliseconds: 900),
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 38,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                      color: DnkColors.textOnGold,
                    ),
                  ),
                if (wallet.isUnlimited) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: DnkColors.textOnGold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: DnkColors.textOnGold.withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Text(
                        'KHÔNG GIỚI HẠN',
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: DnkColors.textOnGold,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _summaryChip(
                  'Cấp ${wallet.level}',
                  Icons.military_tech_outlined,
                ),
                const SizedBox(width: 8),
                _summaryChip(
                  'XP ${formatCount(wallet.xp)}',
                  Icons.bolt_rounded,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Đã nạp ${formatCount(wallet.totalTopup)} · '
                    'Đã dùng ${formatCount(wallet.totalSpent)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.textOnGold.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryChip(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: DnkColors.textOnGold.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: DnkColors.textOnGold),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: DnkColors.textOnGold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _packagesTab() {
    return ArchRefresh(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.md,
          DnkSpacing.lg,
          30,
        ),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 14, color: DnkColors.gold),
              const SizedBox(width: 5),
              Text(
                'Kim cương dùng để tặng quà cho DJ và người hát cùng bạn.',
                style: TextStyle(
                  fontSize: 10.5,
                  color: DnkColors.textTertiary.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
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
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.32,
              ),
              itemCount: _packages.length,
              itemBuilder: (context, index) {
                final package = _packages[index];
                return FadeSlideIn(
                  index: index,
                  child: _PackageCard(
                    package: package,
                    onTap: () => _openTopup(package.id),
                  ),
                );
              },
            ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(DnkSpacing.md),
            decoration: BoxDecoration(
              color: DnkColors.surface2.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(DnkRadius.md),
              border: Border.all(color: DnkColors.borderSoft),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: DnkColors.gold,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    (_wallet?.legalDisclaimer ?? '').isNotEmpty
                        ? _wallet!.legalDisclaimer
                        : 'Tuyên bố miễn trừ pháp lý: DNK Radio KHÔNG tích hợp bất kỳ hình thức cá cược hay cờ bạc nào. Kim Cương dùng để ủng hộ tinh thần DJ/Idol yêu thích (1.000đ = 1 💎). Mức chiết khấu 10% (phòng từ 60 💎) và 30% khi yêu cầu hệ thống thu hồi vật phẩm là phí duy trì vận hành hợp pháp.',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.55,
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

  Future<void> _openKyc18Dialog() async {
    if (!await _ensureRuntimeIntegrityForWallet() || !mounted) return;
    final nameCtrl = TextEditingController();
    final yearCtrl = TextEditingController(text: '2001');
    final cccdCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        title: const Text('Xác minh KYC 18+ (CCCD)'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Theo quy định tài chính & Nghị định 147/2024/NĐ-CP, DJ cần đủ 18 tuổi và xác minh CCCD 12 số trước khi rút Sao về ngân hàng.',
                style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Họ và tên thật trên CCCD'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: yearCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Năm sinh (đủ 18 tuổi)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: cccdCtrl,
                keyboardType: TextInputType.number,
                maxLength: 12,
                decoration: const InputDecoration(labelText: 'Số CCCD 12 chữ số'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Gửi xác minh'),
          ),
        ],
      ),
    );
    final fullName = nameCtrl.text.trim();
    final birthYear = int.tryParse(yearCtrl.text.trim()) ?? 2000;
    final cccd = cccdCtrl.text.trim();
    nameCtrl.dispose();
    yearCtrl.dispose();
    cccdCtrl.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await context.api.submitDjKyc18Plus(
        fullName: fullName,
        birthYear: birthYear,
        citizenIdNumber: cccd,
      );
      if (!mounted) return;
      showSnack(context, 'Đã xác minh KYC 18+ thành công!');
      await _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _openStarCashoutDialog(int currentStars) async {
    if (!await _ensureRuntimeIntegrityForWallet() || !mounted) return;
    final starsCtrl = TextEditingController(
      text: '${currentStars >= 20000 ? currentStars : 20000}',
    );
    final bankCtrl = TextEditingController(text: 'VCB');
    final accCtrl = TextEditingController();
    final holderCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        title: const Text('Rút Sao DJ về Ngân hàng'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Tỷ giá cố định: 1 Sao = 50 VNĐ (Tối thiểu 20.000 Sao = 1.000.000 VNĐ). Giao dịch khóa bất biến với idempotencyKey.',
                style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: starsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Số Sao muốn rút (>= 20.000)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: bankCtrl,
                decoration: const InputDecoration(labelText: 'Mã Ngân hàng (VD: VCB, TCB, MB)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: accCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Số tài khoản nhận tiền'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: holderCtrl,
                decoration: const InputDecoration(labelText: 'Tên chủ tài khoản (không dấu)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Gửi lệnh rút tiền'),
          ),
        ],
      ),
    );
    final stars = int.tryParse(starsCtrl.text.trim()) ?? 0;
    final bank = bankCtrl.text.trim();
    final acc = accCtrl.text.trim();
    final holder = holderCtrl.text.trim();
    starsCtrl.dispose();
    bankCtrl.dispose();
    accCtrl.dispose();
    holderCtrl.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await context.api.requestStarCashout(
        starsToCashout: stars,
        bankCode: bank,
        bankAccountNumber: acc,
        accountHolderName: holder,
        idempotencyKey: 'cashout-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (!mounted) return;
      showSnack(context, 'Đã tạo lệnh rút Sao thành công, đang chờ đối soát chi trả.');
      await Future.wait([
        _load(silent: true),
        context.read<AuthState>().refreshUser(),
      ]);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Future<void> _openDiamondBuybackDialog(WalletInfo wallet) async {
    if (!await _ensureRuntimeIntegrityForWallet() || !mounted) return;
    if (wallet.isVfxTestAccount) {
      showSnack(
        context,
        'Tài khoản test hiệu ứng (0 xu thật) không hỗ trợ thu hồi tiền mặt.',
        isError: true,
      );
      return;
    }
    if (wallet.isUnlimited) {
      showSnack(context, 'Tài khoản không hỗ trợ thu hồi tiền mặt.', isError: true);
      return;
    }
    final minDiamonds = wallet.minCashoutDiamonds > 0 ? wallet.minCashoutDiamonds : 50;
    final feePct = wallet.buybackFeePct.clamp(0, 90);
    final diamondsCtrl = TextEditingController(
      text: '${wallet.diamonds >= minDiamonds ? wallet.diamonds : minDiamonds}',
    );
    final bankCtrl = TextEditingController(text: 'MB Bank');
    final accCtrl = TextEditingController();
    final holderCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String? inlineError;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final qty = int.tryParse(diamondsCtrl.text.trim()) ?? 0;
          final grossVnd = qty > 0 ? qty * 1000 : 0;
          final feeVnd = (grossVnd * feePct / 100).round();
          final netVnd = grossVnd - feeVnd;
          return AlertDialog(
            backgroundColor: DnkColors.surface2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: DnkColors.border),
            ),
            title: const Text(
              'Thu Hồi Kim Cương / Đổi Thưởng',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: DnkColors.gold.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      'Khi gửi yêu cầu, hệ thống sẽ TRỪ NGAY lập tức số Kim Cương khỏi ví và áp dụng chiết khấu $feePct% phí duy trì vận hành. '
                      'Hệ thống sẽ đối soát & chuyển khoản ${100 - feePct}% còn lại cho bạn.\n'
                      'Lưu ý: DNK Radio tuyệt đối không có tính năng cá cược/cờ bạc.',
                      style: const TextStyle(fontSize: 11, height: 1.45, color: DnkColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: diamondsCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setLocal(() => inlineError = null),
                    decoration: InputDecoration(
                      labelText: 'Số Kim Cương muốn thu hồi (Tối thiểu $minDiamonds 💎)',
                      helperText: 'Số dư hiện có: ${formatThousands(wallet.diamonds)} 💎',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (qty >= minDiamonds)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: DnkColors.ink.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• Trừ ngay: -${formatThousands(qty)} 💎 (${formatVnd(grossVnd)})',
                            style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                          ),
                          Text(
                            '• Chiết khấu vận hành $feePct%: -${formatVnd(feeVnd)}',
                            style: const TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
                          ),
                          Text(
                            '• Thực nhận về ngân hàng (${100 - feePct}%): ${formatVnd(netVnd)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: DnkColors.goldBright,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bankCtrl,
                    onChanged: (_) => setLocal(() => inlineError = null),
                    decoration: const InputDecoration(labelText: 'Ngân hàng nhận tiền (VD: MB Bank, Vietcombank)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: accCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setLocal(() => inlineError = null),
                    decoration: const InputDecoration(labelText: 'Số tài khoản ngân hàng'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: holderCtrl,
                    textCapitalization: TextCapitalization.characters,
                    onChanged: (_) => setLocal(() => inlineError = null),
                    decoration: const InputDecoration(labelText: 'Tên chủ tài khoản (viết hoa không dấu)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Ghi chú (tuỳ chọn)'),
                  ),
                  if (inlineError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      inlineError!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: DnkColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Huỷ'),
              ),
              ElevatedButton(
                onPressed: () {
                  final parsedQty = int.tryParse(diamondsCtrl.text.trim()) ?? 0;
                  if (parsedQty < minDiamonds) {
                    setLocal(() => inlineError = 'Cần tối thiểu $minDiamonds Kim Cương để thu hồi.');
                    return;
                  }
                  if (parsedQty > wallet.diamonds) {
                    setLocal(() => inlineError = 'Số Kim Cương vượt quá số dư hiện có (${formatThousands(wallet.diamonds)} 💎).');
                    return;
                  }
                  if (bankCtrl.text.trim().length < 2) {
                    setLocal(() => inlineError = 'Vui lòng nhập tên ngân hàng nhận tiền.');
                    return;
                  }
                  if (accCtrl.text.trim().length < 5) {
                    setLocal(() => inlineError = 'Số tài khoản ngân hàng không hợp lệ.');
                    return;
                  }
                  if (holderCtrl.text.trim().length < 2) {
                    setLocal(() => inlineError = 'Vui lòng nhập tên chủ tài khoản.');
                    return;
                  }
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('Trừ KC & Gửi yêu cầu'),
              ),
            ],
          );
        },
      ),
    );

    final qty = int.tryParse(diamondsCtrl.text.trim()) ?? 0;
    final bank = bankCtrl.text.trim();
    final acc = accCtrl.text.trim();
    final holder = holderCtrl.text.trim();
    final note = noteCtrl.text.trim();
    diamondsCtrl.dispose();
    bankCtrl.dispose();
    accCtrl.dispose();
    holderCtrl.dispose();
    noteCtrl.dispose();
    if (confirmed != true || !mounted) return;

    try {
      await context.api.requestDiamondCashout(
        diamonds: qty,
        bankName: bank,
        bankAccountNumber: acc,
        accountHolderName: holder,
        note: note,
        idempotencyKey: 'buyback-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (!mounted) return;
      showSnack(context, 'Đã trừ ${formatThousands(qty)} 💎 và gửi yêu cầu thu hồi thành công!');
      await Future.wait([
        _load(silent: true),
        context.read<AuthState>().refreshUser(),
      ]);
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    }
  }

  Widget _djStarsCashoutTab() {
    final wallet = _wallet ?? const WalletInfo();
    final stars = (_dualLedger?['stars'] as num?)?.toInt() ?? 0;
    final estVnd = (_dualLedger?['estimatedVnd'] as num?)?.toInt() ?? (stars * 50);
    final kycStatus = '${_dualLedger?['kycStatus'] ?? 'unverified'}';
    final age18 = _dualLedger?['age18Verified'] == true;
    final rawCashouts = _dualLedger?['cashouts'];
    final cashouts = rawCashouts is List ? rawCashouts : const <dynamic>[];

    return ArchRefresh(
      onRefresh: () => _load(silent: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          DnkSpacing.lg,
          DnkSpacing.md,
          DnkSpacing.lg,
          30,
        ),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        children: [
          // v8.0.0 Primary Diamond Buyback (30% platform fee, immediate atomic deduction)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(DnkRadius.lg),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.48)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.currency_exchange_rounded, color: DnkColors.goldBright, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Thu Hồi Kim Cương / Đổi Thưởng (Chiết khấu 30%)',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  wallet.isVfxTestAccount
                      ? 'Tài khoản test hiệu ứng (0 xu thật · không rút tiền)'
                      : wallet.isUnlimited
                      ? 'Số dư: ∞ Kim Cương'
                      : 'Số dư khả dụng: ${formatThousands(wallet.diamonds)} 💎 (~${formatVnd(wallet.diamonds * (1000 - wallet.buybackFeePct * 10))} sau chiết khấu ${wallet.buybackFeePct}%)',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Hệ thống thu hồi lại vật phẩm Kim Cương và chi trả 70% giá trị VNĐ về ngân hàng bạn đăng ký (trừ 30% phí duy trì hạ tầng). Kim Cương được trừ ngay khi bấm gửi để đảm bảo an toàn sổ cái.',
                  style: TextStyle(fontSize: 11, height: 1.45, color: DnkColors.textSecondary),
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'Gửi yêu cầu Thu hồi Kim Cương',
                  icon: Icons.account_balance_wallet_rounded,
                  onPressed: () => _openDiamondBuybackDialog(wallet),
                ),
                if (_diamondCashouts.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Yêu cầu thu hồi Kim Cương của bạn',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  for (final item in _diamondCashouts)
                    Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(
                        color: DnkColors.ink.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '-${formatThousands((item['diamondsGross'] as num?)?.toInt() ?? 0)} 💎 → ${formatVnd((item['netPayoutVnd'] as num?)?.toInt() ?? 0)}',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: DnkColors.goldBright),
                                ),
                                Text(
                                  '${item['bankName'] ?? ''} · ${item['bankAccountNumber'] ?? ''} (${item['accountHolderName'] ?? ''})',
                                  style: const TextStyle(fontSize: 10.5, color: DnkColors.textSecondary),
                                ),
                                if ('${item['reviewReason'] ?? ''}'.isNotEmpty)
                                  Text(
                                    'Admin: ${item['reviewReason']}',
                                    style: const TextStyle(fontSize: 10, color: DnkColors.textTertiary),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: item['status'] == 'approved'
                                  ? DnkColors.success.withValues(alpha: 0.18)
                                  : item['status'] == 'rejected'
                                      ? DnkColors.danger.withValues(alpha: 0.18)
                                      : DnkColors.gold.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              item['status'] == 'approved'
                                  ? 'Đã chuyển'
                                  : item['status'] == 'rejected'
                                      ? 'Đã hoàn KC'
                                      : 'Chờ duyệt',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: item['status'] == 'approved'
                                    ? DnkColors.success
                                    : item['status'] == 'rejected'
                                        ? DnkColors.danger
                                        : DnkColors.goldBright,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: DnkColors.surface2,
              borderRadius: BorderRadius.circular(DnkRadius.lg),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.stars_rounded, color: DnkColors.goldBright, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Sổ cái Sao DJ (Dual-Ledger)',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: age18
                            ? DnkColors.success.withValues(alpha: 0.16)
                            : DnkColors.gold.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        age18 ? 'KYC 18+ Đã duyệt' : 'KYC: $kycStatus',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: age18 ? DnkColors.success : DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${formatThousands(stars)} Sao',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: DnkColors.goldBright,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Quy đổi tạm tính: ${formatVnd(estVnd)} (1 Sao = 50 VNĐ · Thưởng +5% cùng Gia tộc)',
                  style: const TextStyle(fontSize: 11.5, color: DnkColors.textSecondary),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (!age18) ...[
                      Expanded(
                        child: SecondaryButton(
                          label: 'Xác minh KYC 18+',
                          icon: Icons.verified_user_outlined,
                          onPressed: _openKyc18Dialog,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: PrimaryButton(
                        label: 'Rút Sao về Ngân hàng',
                        icon: Icons.account_balance_rounded,
                        onPressed: () => _openStarCashoutDialog(stars),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Lịch sử lệnh rút Sao',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (cashouts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Chưa có lệnh rút Sao nào. Tích đủ 20.000 Sao (1.000.000 VNĐ) để tạo yêu cầu rút tiền.',
                style: TextStyle(fontSize: 12, color: DnkColors.textTertiary),
              ),
            )
          else
            for (final raw in cashouts.whereType<Map>())
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.payments_outlined, color: DnkColors.gold),
                title: Text(
                  'Rút ${formatThousands((raw['starsDebited'] as num?)?.toInt() ?? 0)} Sao → ${formatVnd((raw['payoutVnd'] as num?)?.toInt() ?? 0)}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Trạng thái: ${raw['status'] ?? 'pending'}',
                  style: const TextStyle(fontSize: 11.5, color: DnkColors.textTertiary),
                ),
              ),
        ],
      ),
    );
  }

  Widget _historyTab() {
    return ArchRefresh(
      onRefresh: () => _load(silent: true),
      child: _transactions.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              children: [
                const SizedBox(height: 48),
                EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Chưa có giao dịch nào',
                  message: 'Lịch sử nạp kim cương và tặng quà của bạn sẽ hiển thị tại đây.',
                  actionLabel: 'Nạp kim cương',
                  onAction: () => _openTopup(),
                  compact: true,
                ),
                const SizedBox(height: 12),
                const Center(child: AnimatedGoldHairline(width: 90)),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                DnkSpacing.lg,
                DnkSpacing.sm,
                DnkSpacing.lg,
                30,
              ),
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              itemCount: _transactions.length + (_hasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _transactions.length) {
                  return Center(
                    child: _loadingMore
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DnkColors.gold,
                              ),
                            ),
                          )
                        : TextButton(
                            onPressed: _loadMoreTransactions,
                            child: const Text('Tải thêm giao dịch'),
                          ),
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FadeSlideIn(
                      index: index % 10,
                      child: _TransactionRow(
                        transaction: _transactions[index],
                      ),
                    ),
                    if (index < _transactions.length - 1)
                      const PremiumDivider(indent: 54),
                  ],
                );
              },
            ),
    );
  }
}

class _WalletSkeleton extends StatelessWidget {
  const _WalletSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(
        DnkSpacing.lg,
        DnkSpacing.sm,
        DnkSpacing.lg,
        24,
      ),
      children: const [
        ShimmerBox(height: 142, radius: DnkRadius.lg),
        SizedBox(height: 18),
        Center(child: ShimmerBox(width: 180, height: 14)),
        SizedBox(height: 18),
        SkeletonListTile(leadingSize: 48, leadingRadius: 12),
        SkeletonListTile(leadingSize: 48, leadingRadius: 12),
        SkeletonListTile(leadingSize: 48, leadingRadius: 12),
      ],
    );
  }
}

class _PackageCard extends StatelessWidget {
  const _PackageCard({required this.package, required this.onTap});

  final TopupPackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: DnkColors.surface2,
          borderRadius: BorderRadius.circular(DnkRadius.md),
          border: Border.all(
            color: (package.badge ?? '').isNotEmpty
                ? DnkColors.gold.withValues(alpha: 0.5)
                : DnkColors.borderSoft,
          ),
          gradient: (package.badge ?? '').isNotEmpty
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0x1AD4A24C), Color(0x00000000)],
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.diamond_rounded,
                  size: 16,
                  color: DnkColors.goldBright,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: CountUpText(
                      value: package.total,
                      formatter: formatThousands,
                      duration: const Duration(milliseconds: 700),
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.goldBright,
                      ),
                    ),
                  ),
                ),
                if ((package.badge ?? '').isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: DnkColors.live.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      package.badge!,
                      style: const TextStyle(
                        fontSize: 7.5,
                        fontWeight: FontWeight.w800,
                        color: DnkColors.live,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Text(
              package.bonus > 0
                  ? '${package.name} · +${formatCount(package.bonus)} thưởng'
                  : package.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                color: DnkColors.textTertiary,
              ),
            ),
            const SizedBox(height: 3),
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

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.transaction});

  final Transaction transaction;

  @override
  Widget build(BuildContext context) {
    final credit = transaction.isCredit;
    final color = credit ? DnkColors.success : DnkColors.danger;
    final icon = switch (transaction.type) {
      'topup' => Icons.add_card_rounded,
      'gift_sent' => Icons.card_giftcard_rounded,
      'gift_received' => Icons.redeem_rounded,
      'bouquet_tip_sent' => Icons.local_florist_rounded,
      'bouquet_tip_received' => Icons.local_florist_rounded,
      'diamond_cashout' => Icons.currency_exchange_rounded,
      'diamond_cashout_refund' => Icons.replay_rounded,
      'admin_grant' => Icons.workspace_premium_outlined,
      'refund' => Icons.replay_rounded,
      _ => Icons.receipt_long_outlined,
    };
    final label = switch (transaction.type) {
      'topup' => 'Nạp kim cương',
      'gift_sent' => 'Tặng quà',
      'gift_received' => 'Nhận quà',
      'bouquet_tip_sent' => 'Tặng Bóa Hoa bài viết',
      'bouquet_tip_received' => 'Nhận Bóa Hoa bài viết',
      'diamond_cashout' => 'Thu hồi Kim Cương',
      'diamond_cashout_refund' => 'Hoàn Kim Cương thu hồi',
      'admin_grant' => 'Hệ thống thưởng',
      'refund' => 'Hoàn kim cương',
      _ => 'Giao dịch',
    };
    final counterparty = transaction.counterparty?.displayName;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          ArchThumb(
            size: 38,
            accent: color,
            child: ColoredBox(
              color: color.withValues(alpha: 0.10),
              child: Center(child: Icon(icon, size: 18, color: color)),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.description ?? label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: DnkColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    label,
                    ?counterparty,
                    timeAgo(transaction.createdAt),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CountUpText(
                value: transaction.amount,
                formatter: (v) => '${credit ? '+' : ''}${formatThousands(v)}',
                duration: const Duration(milliseconds: 700),
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                'Số dư ${formatThousands(transaction.balanceAfter)}',
                style: const TextStyle(
                  fontSize: 9.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
