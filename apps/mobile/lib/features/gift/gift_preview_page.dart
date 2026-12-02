import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'chang_e_effect.dart';
import 'gift3d_player.dart';
import 'gift_banner.dart';
import 'gift_catalog_sheet.dart';
import 'gift_sound_service.dart';

/// Debug/QA playground for the gift feature.
///
/// Open it directly at `/#/dev/gift` (no live room needed). The effect fills the
/// screen and is scrubbable: play/pause, loop, beat jumps, golden-moon variant,
/// title on/off, plus live previews of the catalog sheet and the banner.
///
/// QA keyboard scrubbing (also used by the headless-Chrome runtime captures):
/// `1..9` jump to 1.45/2/3/5/7/7.4/9/11/13.45 s (paused), `J`/`K` step ±0.4 s,
/// `P`/Space play-pause, `H` hide controls, `G` golden moon, `T` title.
class GiftPreviewPage extends StatefulWidget {
  const GiftPreviewPage({super.key});

  @override
  State<GiftPreviewPage> createState() => _GiftPreviewPageState();
}

class _GiftPreviewPageState extends State<GiftPreviewPage>
    with SingleTickerProviderStateMixin {
  static const Duration _effectDuration = ChangEEffect.totalDuration;

  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: _effectDuration,
  );

  bool _playing = true;
  bool _loop = true;
  bool _goldenMoon = false;
  bool _showTitle = true;
  bool _controlsVisible = true;
  bool _expanded = false;
  bool _soundOn = false;
  bool _unlimited = false;
  bool _tripleCount = false;
  bool _bannerVisible = false;
  Timer? _bannerTimer;

  @override
  void initState() {
    super.initState();
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed && _loop) {
        _progress.forward(from: 0);
        if (_soundOn) unawaited(playGiftSound('hangnga'));
      }
    });
    _progress.forward();
    setGiftSoundMuted(true);
    // Warm the offline-rendered 3D sprites so Q/W/E/R/Z/X are instant.
    unawaited(Gift3dAssets.warmAll());
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _progress.dispose();
    unawaited(stopGiftSound());
    super.dispose();
  }

  GiftDef _demoGift({String code = 'hangnga', int diamonds = 100}) {
    const names = <String, String>{
      'hangnga': 'Hằng Nga nhảy múa dưới ánh trăng',
      'trangsang': 'Trăng sáng',
      'longden': 'Lồng đèn trung thu',
      'sao': 'Ngôi sao may mắn',
      'tim': 'Trái tim rung động',
      'bonghoa': 'Bông hoa nhỏ',
      'phuonghoang': 'Phượng hoàng lửa',
    };
    const emojis = <String, String>{
      'hangnga': '🌙',
      'trangsang': '🌕',
      'longden': '🏮',
      'sao': '⭐',
      'tim': '❤️',
      'bonghoa': '🌸',
      'phuonghoang': '🔥',
    };
    return GiftDef(
      code: code,
      name: names[code] ?? code,
      description: 'Món quà thử nghiệm trên màn hình QA.',
      diamonds: diamonds,
      emoji: emojis[code] ?? '🎁',
      effect: code == 'hangnga' ? 'chang_e_fullscreen' : 'sparkle',
      rarity: code == 'hangnga' || code == 'phuonghoang' ? 'legendary' : 'common',
    );
  }

  List<GiftDef> get _demoCatalog => [
        _demoGift(),
        _demoGift(code: 'phuonghoang', diamonds: 500),
        _demoGift(code: 'longden', diamonds: 99),
        _demoGift(code: 'trangsang', diamonds: 50),
        _demoGift(code: 'sao', diamonds: 20),
        _demoGift(code: 'tim', diamonds: 5),
        _demoGift(code: 'bonghoa', diamonds: 1),
      ];

  GiftEvent _demoEvent() => GiftEvent(
        eventId: 'preview-hangnga',
        roomId: 'preview-room',
        gift: _demoGift(),
        sender: const User(
          id: 'sender-1',
          username: 'lan_ngoc',
          displayName: 'Lân Ngọc',
        ),
        receiver: const User(
          id: 'receiver-1',
          username: 'thuy_duy',
          displayName: 'Thùy Duy',
        ),
        startsAtMs: DateTime.now().millisecondsSinceEpoch,
        count: _tripleCount ? 3 : 1,
        durationMs: _effectDuration.inMilliseconds,
      );
  GiftEvent _eventFor(String code) {
    const diamonds = <String, int>{
      'tim': 5,
      'trangsang': 50,
      'bonghoa': 1,
      'longden': 99,
      'sao': 20,
      'phuonghoang': 500,
    };
    return GiftEvent(
      eventId: 'preview-$code',
      roomId: 'preview-room',
      gift: _demoGift(code: code, diamonds: diamonds[code] ?? 1),
      sender: const User(
        id: 'sender-1',
        username: 'lan_ngoc',
        displayName: 'Lân Ngọc',
      ),
      receiver: const User(
        id: 'receiver-1',
        username: 'thuy_duy',
        displayName: 'Thùy Duy',
      ),
      startsAtMs: DateTime.now().millisecondsSinceEpoch,
      count: 1,
      durationMs: 5200,
    );
  }

  void _togglePlay() {
    setState(() {
      _playing = !_playing;
      if (_playing) {
        if (_progress.value >= 1) _progress.forward(from: 0);
        _progress.forward();
        if (_soundOn) unawaited(playGiftSound('hangnga'));
      } else {
        _progress.stop();
        unawaited(stopGiftSound());
      }
    });
  }

  void _jumpTo(double seconds) {
    final totalSeconds = _effectDuration.inMilliseconds / 1000.0;
    _progress.value = (seconds / totalSeconds).clamp(0.0, 1.0);
    if (_playing) _progress.forward();
    setState(() {});
  }

  static String _beatLabel(double beat) => beat == beat.roundToDouble()
      ? '${beat.round()}s'
      : '${beat.toStringAsFixed(1)}s';

  void _toggleSound() {
    setState(() => _soundOn = !_soundOn);
    setGiftSoundMuted(!_soundOn);
    if (_soundOn) {
      unawaited(playGiftSound('hangnga'));
    } else {
      unawaited(stopGiftSound());
    }
  }

  void _showBanner() {
    _bannerTimer?.cancel();
    setState(() => _bannerVisible = true);
    _bannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _bannerVisible = false);
    });
  }

  Future<void> _openCatalog() async {
    final selection = await GiftCatalogSheet.show(
      context,
      gifts: _demoCatalog,
      balance: 1250,
      unlimited: _unlimited,
      receiverName: 'Thùy Duy',
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          selection == null ? 'Đã huỷ chọn quà' : 'Đã chọn: ${selection.name} (${selection.diamonds}💎)',
          style: const TextStyle(fontFamily: 'BeVietnamPro', fontSize: 13),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // QA KEYBOARD SCRUBBING (used by headless-Chrome screenshots on the real web
  // build, where clicking a canvas slider is unreliable):
  //   1..9  jump to 1 / 2 / 3 / 5 / 7 / 9 / 11 / 13 / 13.45 s (paused)
  //   J/K   step -0.4 s / +0.4 s        P or Space  play / pause
  //   H     hide/show controls   G  golden-moon   T  title on/off
  //   S     sound on/off (proves which music asset the runtime fetches)
  //   3D gift previews (offline-rendered sprites):
  //   Q=tim  W=trangsang  E=bonghoa  R=longden  Z=sao  X=phuonghoang  B=close
  // ---------------------------------------------------------------------------
  GiftEvent? _gift3dEvent;

  static final Map<LogicalKeyboardKey, String> _gift3dKeys =
      <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.keyQ: 'tim',
    LogicalKeyboardKey.keyW: 'trangsang',
    LogicalKeyboardKey.keyE: 'bonghoa',
    LogicalKeyboardKey.keyR: 'longden',
    LogicalKeyboardKey.keyZ: 'sao',
    LogicalKeyboardKey.keyX: 'phuonghoang',
  };

  KeyEventResult _handleQaKey(KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final gift3dCode = _gift3dKeys[key];
    if (gift3dCode != null) {
      setState(() {
        _gift3dEvent = _eventFor(gift3dCode);
        _controlsVisible = false;
      });
      unawaited(playGiftSound(gift3dCode));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      setState(() => _gift3dEvent = null);
      return KeyEventResult.handled;
    }
    final jumps = <LogicalKeyboardKey, double>{
      LogicalKeyboardKey.digit1: 1.0,
      LogicalKeyboardKey.digit2: 2.0,
      LogicalKeyboardKey.digit3: 3.0,
      LogicalKeyboardKey.digit4: 5.0,
      LogicalKeyboardKey.digit5: 7.0,
      LogicalKeyboardKey.digit6: 9.0,
      LogicalKeyboardKey.digit7: 11.0,
      LogicalKeyboardKey.digit8: 13.0,
      LogicalKeyboardKey.digit9: 13.45,
    };
    final jump = jumps[key];
    if (jump != null) {
      _qaJumpTo(jump);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyJ) {
      _qaStep(-0.4);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyK) {
      _qaStep(0.4);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyP || key == LogicalKeyboardKey.space) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS) {
      _toggleSound();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyH) {
      setState(() => _controlsVisible = !_controlsVisible);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyG) {
      setState(() => _goldenMoon = !_goldenMoon);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyT) {
      setState(() => _showTitle = !_showTitle);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  double get _totalSeconds => _effectDuration.inMilliseconds / 1000.0;

  void _qaJumpTo(double seconds) {
    _progress.stop();
    _progress.value = (seconds / _totalSeconds).clamp(0.0, 1.0);
    setState(() => _playing = false);
    if (_soundOn) unawaited(playGiftSound('hangnga'));
  }

  void _qaStep(double delta) => _qaJumpTo(
        (_progress.value * _totalSeconds + delta).clamp(0.0, _totalSeconds),
      );

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) => _handleQaKey(event),
      child: Scaffold(
        backgroundColor: DnkColors.ink,
        body: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: ChangEEffect(
                event: _demoEvent(),
                progress: _progress,
                goldenMoon: _goldenMoon,
                showTitle: _showTitle,
              ),
            ),
            if (_bannerVisible)
              Positioned(
                left: 16,
                right: 16,
                top: MediaQuery.paddingOf(context).top + 12,
                child: SafeArea(child: GiftBanner.fromEvent(_demoEvent())),
              ),
            if (_controlsVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildControls(context),
              ),
            if (!_controlsVisible)
              Positioned(
                right: 12,
                top: MediaQuery.paddingOf(context).top + 8,
                child: _roundButton(
                  icon: Icons.visibility_outlined,
                  onTap: () => setState(() => _controlsVisible = true),
                ),
              ),
            if (_controlsVisible)
              Positioned(
                left: 12,
                top: MediaQuery.paddingOf(context).top + 8,
                child: _roundButton(
                  icon: Icons.arrow_back_rounded,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
              ),
            // Offline-rendered 3D gift preview (keys Q/W/E/R/Z/X, B closes).
            if (_gift3dEvent != null)
              Positioned.fill(
                child: Gift3dPlayer(event: _gift3dEvent!),
              ),
          ],
        ),
      ),
    );
  }

  Widget _roundButton({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: DnkColors.ink.withValues(alpha: 0.66),
          border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35)),
        ),
        child: Icon(icon, size: 19, color: DnkColors.goldBright),
      ),
    );
  }

  Widget _buildControls(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            DnkColors.ink.withValues(alpha: 0.86),
            DnkColors.ink.withValues(alpha: 0.97),
          ],
          stops: const [0.0, 0.42, 1.0],
        ),
        border: Border(top: BorderSide(color: DnkColors.gold.withValues(alpha: 0.16))),
      ),
      padding: EdgeInsets.fromLTRB(12, 12, 12, 8 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _progress,
            builder: (context, _) {
              final seconds = (_progress.value * _effectDuration.inMilliseconds / 1000);
              return Row(
                children: [
                  _controlButton(
                    icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    onTap: _togglePlay,
                  ),
                  Expanded(
                    child: Slider(
                      value: _progress.value.clamp(0.0, 1.0),
                      onChanged: (v) {
                        _progress.value = v;
                        setState(() => _playing = false);
                      },
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${seconds.toStringAsFixed(1)}s',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 11,
                        color: DnkColors.textSecondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _chip(
                        icon: Icons.repeat_rounded,
                        label: 'Lặp',
                        active: _loop,
                        onTap: () => setState(() => _loop = !_loop),
                      ),
                      const SizedBox(width: 6),
                      _chip(
                        icon: Icons.nightlight_round,
                        label: 'Trăng vàng',
                        active: _goldenMoon,
                        onTap: () => setState(() => _goldenMoon = !_goldenMoon),
                      ),
                      const SizedBox(width: 6),
                      _chip(
                        icon: Icons.title_rounded,
                        label: 'Tiêu đề',
                        active: _showTitle,
                        onTap: () => setState(() => _showTitle = !_showTitle),
                      ),
                      const SizedBox(width: 6),
                      _chip(
                        icon: _soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                        label: 'm thanh',
                        active: _soundOn,
                        onTap: _toggleSound,
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _controlButton(
                icon: _expanded ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                onTap: () => setState(() => _expanded = !_expanded),
              ),
              const SizedBox(width: 4),
              _controlButton(
                icon: Icons.visibility_off_outlined,
                onTap: () => setState(() => _controlsVisible = false),
              ),
            ],
          ),
          if (_expanded) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'MỐC',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: DnkColors.textTertiary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // The seven beats of the 14 s choreography.
                        for (final beat in ChangEEffect.beats)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: GestureDetector(
                              onTap: () => _jumpTo(beat),
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: DnkColors.surface2,
                                  border: Border.all(
                                    color: DnkColors.borderSoft,
                                  ),
                                ),
                                child: Text(
                                  _beatLabel(beat),
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 10,
                                    color: DnkColors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _actionButton(
                    icon: Icons.card_giftcard_rounded,
                    label: 'Hộp quà',
                    onTap: _openCatalog,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _actionButton(
                    icon: Icons.notifications_active_outlined,
                    label: 'Banner',
                    onTap: _showBanner,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _actionButton(
                    icon: Icons.all_inclusive_rounded,
                    label: '∞ Ví',
                    onTap: () => setState(() => _unlimited = !_unlimited),
                    active: _unlimited,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _actionButton(
                    icon: Icons.filter_3_rounded,
                    label: '×3',
                    onTap: () => setState(() => _tripleCount = !_tripleCount),
                    active: _tripleCount,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _controlButton({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: DnkColors.surface2,
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Icon(icon, size: 18, color: DnkColors.textSecondary),
      ),
    );
  }

  Widget _chip({
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: active ? DnkColors.gold.withValues(alpha: 0.16) : DnkColors.surface2,
          border: Border.all(
            color: active ? DnkColors.gold.withValues(alpha: 0.6) : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? DnkColors.goldBright : DnkColors.textTertiary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: active ? DnkColors.goldBright : DnkColors.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 34,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: active ? DnkColors.goldGradient : null,
          color: active ? null : DnkColors.surface2,
          border: Border.all(
            color: active ? DnkColors.goldBright : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: active ? DnkColors.textOnGold : DnkColors.textSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: active ? DnkColors.textOnGold : DnkColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
