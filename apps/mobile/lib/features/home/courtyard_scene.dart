import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart' show DnkAvatar, ShimmerBox;
import '../common/motion.dart';
import '../common/room_card.dart' show ArchWindow;
import '../common/ui.dart' show kShellNavHeight;
import 'courtyard_lantern.dart';
import 'courtyard_presence.dart';
import 'courtyard_ritual.dart';

// ============================================================================
// SN TRĂNG — a living moonlit courtyard
//
// The Home screen is a place, not a list. Live rooms hang as paper lanterns in
// a walled courtyard; the real listener count decides how big and how warm a
// lantern is, followed DJs glow in a small rail above the wall, and the moon
// follows the real clock. Fireflies drift around the lanterns, a meteor crosses
// the sky now and then, and the lantern by the gate is yours to light once a
// day.
//
// Performance model:
//  * the whole still scene (sky, stars, moon, wall, niches, brackets, floor,
//    pool, gate, posts, vignette) is recorded ONCE into a `ui.Picture` per
//    size/moon-minute/lantern-count;
//  * only fireflies, meteor + chime, lantern sway and the ritual flame animate,
//    each inside its own RepaintBoundary; nothing animates under `reduceMotion`.
// ============================================================================

/// One hanging-lantern slot in the courtyard.
class LanternSlot {
  const LanternSlot({
    required this.index,
    required this.center,
    required this.bodySize,
    required this.labelWidth,
    required this.row,
    required this.phase,
  });

  final int index;

  /// Centre of the lantern body.
  final Offset center;
  final double bodySize;
  final double labelWidth;

  /// 0 = featured (closest), 1/2 = the hanging rows.
  final int row;
  final double phase;
}

/// All geometric decisions for the courtyard at one viewport size.
class CourtyardLayout {
  CourtyardLayout._({
    required this.size,
    required this.padding,
    required this.appBarBottom,
    required this.contentBottom,
    required this.wallTop,
    required this.floorY,
    required this.gateRect,
    required this.ownCenter,
    required this.ownSize,
    required this.clusterCenter,
    required this.tickerY,
    required this.followRailTop,
    required this.slots,
    required this.maxVisible,
  });

  factory CourtyardLayout.of(
    Size size,
    EdgeInsets padding, {
    int roomCount = 7,
  }) {
    final w = size.width;
    final h = size.height;
    final appBarBottom = padding.top + 54;
    final contentBottom = h - (kShellNavHeight + padding.bottom + 12);
    final wallTop = appBarBottom + (contentBottom - appBarBottom) * 0.24;
    final floorY = contentBottom - 62;
    final compact = h < 760;

    final gateWidth = (w * 0.32).clamp(104.0, 156.0);
    final gateHeight = math
        .min(104.0, floorY - wallTop - 150)
        .clamp(60.0, 104.0);
    final gateRect = Rect.fromLTWH(
      (w - gateWidth) / 2,
      floorY - gateHeight,
      gateWidth,
      gateHeight,
    );

    final zoneTop = wallTop + (compact ? 42 : 52);
    final zoneBottom = gateRect.top - 8;
    final zoneH = math.max(90.0, zoneBottom - zoneTop);

    final featuredSize = (w * 0.152).clamp(44.0, 64.0);
    final rowSize = (w * 0.092).clamp(25.0, 38.0);
    final featuredLabel = (w * 0.40).clamp(126.0, 176.0);
    final labelWidth = (w * 0.272).clamp(90.0, 116.0);

    final row2Y = zoneTop + zoneH * 0.52;
    final row3Y = zoneTop + zoneH * 0.84;

    final capped = roomCount <= 0 ? 1 : roomCount.clamp(1, 7);
    final slots = <LanternSlot>[
      LanternSlot(
        index: 0,
        center: Offset(w / 2, zoneTop + zoneH * 0.12),
        bodySize: featuredSize,
        labelWidth: featuredLabel,
        row: 0,
        phase: 0.0,
      ),
    ];
    var remaining = capped - 1;
    final row1Count = math.min(3, math.max(0, remaining));
    remaining -= row1Count;
    final row2Count = math.min(3, math.max(0, remaining));
    final row1Xs = _xsFor(row1Count, w);
    final row2Xs = _xsFor(row2Count, w);
    for (var i = 0; i < row1Count; i++) {
      slots.add(
        LanternSlot(
          index: 1 + i,
          center: Offset(row1Xs[i], row2Y),
          bodySize: rowSize,
          labelWidth: labelWidth,
          row: 1,
          phase: 0.55 + i * 0.85,
        ),
      );
    }
    for (var i = 0; i < row2Count; i++) {
      slots.add(
        LanternSlot(
          index: 1 + row1Count + i,
          center: Offset(row2Xs[i], row3Y),
          bodySize: rowSize * 0.92,
          labelWidth: labelWidth,
          row: 2,
          phase: 1.75 + i * 0.7,
        ),
      );
    }
    // Compact screens only own one hanging row (the rest live in the cluster
    // sheet): drop the far row entirely so labels never collide.
    final visibleSlots = compact
        ? slots.where((slot) => slot.row <= 1).toList(growable: false)
        : slots;

    final ownSize = (w * 0.095).clamp(28.0, 38.0);
    final ownCenter = Offset(w * 0.175, floorY - 56);
    final clusterCenter = Offset(w * 0.825, floorY - 56);

    return CourtyardLayout._(
      size: size,
      padding: padding,
      appBarBottom: appBarBottom,
      contentBottom: contentBottom,
      wallTop: wallTop,
      floorY: floorY,
      gateRect: gateRect,
      ownCenter: ownCenter,
      ownSize: ownSize,
      clusterCenter: clusterCenter,
      tickerY: floorY + 32,
      followRailTop: appBarBottom + 4,
      slots: visibleSlots,
      maxVisible: roomCount <= 0 ? 0 : visibleSlots.length,
    );
  }

  static List<double> _xsFor(int count, double w) {
    if (count <= 1) return <double>[w * 0.5];
    if (count == 2) return <double>[w * 0.34, w * 0.66];
    return <double>[w * 0.20, w * 0.50, w * 0.80];
  }

  final Size size;
  final EdgeInsets padding;
  final double appBarBottom;
  final double contentBottom;
  final double wallTop;
  final double floorY;
  final Rect gateRect;
  final Offset ownCenter;
  final double ownSize;
  final Offset clusterCenter;
  final double tickerY;
  final double followRailTop;
  final List<LanternSlot> slots;
  final int maxVisible;
}

class _MoonInfo {
  const _MoonInfo({
    required this.center,
    required this.radius,
    required this.illuminated,
    required this.night,
  });

  final Offset center;
  final double radius;

  /// 0 = new moon, 1 = full moon.
  final double illuminated;
  final bool night;
}

/// The moon follows the real clock: it rises from the horizon, climbs to its
/// highest point around midnight and sets again before dawn. The illuminated
/// fraction comes from a simple 29.53-day lunar cycle.
_MoonInfo _moonFor(Size size, EdgeInsets padding, DateTime now) {
  final w = size.width;
  final h = size.height;
  final radius = (w * 0.095).clamp(26.0, 42.0);
  final appBarBottom = padding.top + 54;
  final topLimit = appBarBottom + 72;
  final horizon = padding.top + h * 0.245;
  final hour = now.hour + now.minute / 60.0;
  final night = hour >= 18 || hour < 6;
  double t;
  if (night) {
    final raw = hour >= 18 ? (hour - 18) / 12 : (hour + 6) / 12;
    t = raw <= 0.5 ? raw : 1 - raw;
  } else {
    t = 0.2;
  }
  final x = w * (0.60 + 0.26 * t);
  final arcT = math.sin(math.pi * t.clamp(0.0, 1.0));
  final y = horizon - arcT * (horizon - topLimit);
  final days = now.difference(DateTime(2000, 1, 6, 18, 14)).inMinutes / 1440.0;
  final phase = (days / 29.530588) % 1.0;
  final illuminated = ((1 - math.cos(2 * math.pi * phase)) / 2).clamp(0.0, 1.0);
  return _MoonInfo(
    center: Offset(x, y),
    radius: radius,
    illuminated: illuminated,
    night: night,
  );
}

// ============================================================================
// The scene widget
// ============================================================================

class CourtyardScene extends StatefulWidget {
  const CourtyardScene({
    super.key,
    required this.layout,
    required this.rooms,
    required this.ranks,
    required this.following,
    required this.avatarUrlFor,
    required this.onFollowTap,
    required this.onOpenFollowing,
    required this.empty,
    required this.loading,
    required this.streak,
    required this.lighting,
    required this.remaining,
    required this.hasMore,
    required this.tickerLines,
    required this.palette,
    required this.presence,
    required this.onRoomTap,
    required this.onOwnLanternTap,
    required this.onClusterTap,
    required this.onGateTap,
  });

  final CourtyardLayout layout;

  /// The lanterns to hang (already capped to `layout.maxVisible`).
  final List<Room> rooms;

  /// roomId → leaderboard rank (only 1…3 get a ribbon).
  final Map<String, int> ranks;

  final List<LiveFollow> following;
  final String? Function(String? raw) avatarUrlFor;
  final void Function(LiveFollow follow) onFollowTap;
  final VoidCallback onOpenFollowing;
  final bool empty;
  final bool loading;
  final CourtyardStreak streak;
  final bool lighting;
  final int remaining;
  final bool hasMore;
  final List<String> tickerLines;
  final DayPalette palette;
  final CourtyardPresence presence;
  final void Function(Room room) onRoomTap;
  final VoidCallback onOwnLanternTap;
  final VoidCallback onClusterTap;
  final VoidCallback onGateTap;

  @override
  State<CourtyardScene> createState() => _CourtyardSceneState();
}

class _CourtyardSceneState extends State<CourtyardScene>
    with TickerProviderStateMixin {
  // ---- baking
  ui.Picture? _picture;
  Size _pictureSize = Size.zero;
  int _moonBucket = -1;
  int _pictureRoomCount = -1;
  bool _pictureShowCluster = false;
  DayPalette? _picturePalette;
  Timer? _clockTimer;

  // ---- motion controllers
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 7800),
  );
  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 26000),
  );
  late final AnimationController _scatter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );
  final ValueNotifier<Offset> _scatterPoint = ValueNotifier<Offset>(
    Offset.zero,
  );
  late final AnimationController _meteor = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  late final AnimationController _chime = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final AnimationController _ignite = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  final math.Random _rng = math.Random();
  Timer? _meteorTimer;
  bool _meteorActive = false;
  Offset _meteorHead = Offset.zero;
  bool _reduceMotion = false;

  // ---- interaction state
  Offset? _igniteAt;
  Room? _peekRoom;
  LanternSlot? _peekSlot;

  // ---- derived firefly field
  List<_Fly> _flies = const <_Fly>[];
  int _flySignature = 0;

  @override
  void initState() {
    super.initState();
    _sway.repeat();
    _fly.repeat();
    _scheduleMeteor(first: true);
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      final bucket = _minuteBucket(DateTime.now());
      if (bucket != _moonBucket) setState(() {});
    });
  }

  int _minuteBucket(DateTime now) => (now.hour * 60 + now.minute) ~/ 5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = reduceMotion(context);
    if (reduced != _reduceMotion) {
      _reduceMotion = reduced;
      _syncMotion();
    }
  }

  void _syncMotion() {
    if (_reduceMotion) {
      _sway.stop();
      _fly.stop();
      _meteor.stop();
      _meteorTimer?.cancel();
      _meteorActive = false;
    } else {
      if (!_sway.isAnimating) _sway.repeat();
      if (!_fly.isAnimating) _fly.repeat();
      _scheduleMeteor();
    }
  }

  void _scheduleMeteor({bool first = false}) {
    _meteorTimer?.cancel();
    if (_reduceMotion) return;
    final seconds = first ? 38 + _rng.nextInt(26) : 90 + _rng.nextInt(90);
    _meteorTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted || _reduceMotion) return;
      setState(() => _meteorActive = true);
      _meteor.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        setState(() => _meteorActive = false);
        _scheduleMeteor();
      });
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _meteorTimer?.cancel();
    _sway.dispose();
    _fly.dispose();
    _scatter.dispose();
    _scatterPoint.dispose();
    _meteor.dispose();
    _chime.dispose();
    _ignite.dispose();
    _picture?.dispose();
    super.dispose();
  }

  void _ensurePicture() {
    final now = DateTime.now();
    final bucket = _minuteBucket(now);
    final roomCount = widget.rooms.length;
    final showCluster =
        !widget.empty && (widget.remaining > 0 || widget.hasMore);
    final palette = widget.palette;
    if (_picture != null &&
        _pictureSize == widget.layout.size &&
        _moonBucket == bucket &&
        _pictureRoomCount == roomCount &&
        _pictureShowCluster == showCluster &&
        _picturePalette == palette) {
      return;
    }
    _picture?.dispose();
    _picture = _recordCourtyard(
      widget.layout,
      now,
      palette: palette,
      showCluster: showCluster,
    );
    _pictureSize = widget.layout.size;
    _moonBucket = bucket;
    _pictureRoomCount = roomCount;
    _pictureShowCluster = showCluster;
    _picturePalette = palette;
  }

  List<_Fly> _fliesFor() {
    final signature = Object.hashAll(<Object>[
      ...widget.rooms.map((r) => r.listenerCount),
      widget.presence.totalOnline,
    ]);
    if (signature == _flySignature && _flies.isNotEmpty) return _flies;
    _flySignature = signature;
    final flies = <_Fly>[];
    final maxListeners = widget.rooms.fold<int>(
      1,
      (m, r) => math.max(m, r.listenerCount),
    );
    for (final slot in widget.layout.slots) {
      if (slot.index >= widget.rooms.length) break;
      final listeners = widget.rooms[slot.index].listenerCount;
      final count = (1 + (listeners / maxListeners) * 4).round().clamp(1, 5);
      for (var i = 0; i < count && flies.length < 26; i++) {
        flies.add(
          _Fly(
            anchor: slot.center,
            orbit: slot.bodySize * 0.5 + 12 + _rng.nextDouble() * 26,
            angle: _rng.nextDouble() * math.pi * 2,
            speed: 0.55 + _rng.nextDouble() * 0.85,
            size: 1.0 + _rng.nextDouble() * 1.2,
            alpha: 0.3 + _rng.nextDouble() * 0.45,
            twinkle: 1 + _rng.nextDouble() * 2.4,
            phase: _rng.nextDouble() * math.pi * 2,
          ),
        );
      }
    }
    // a few extra fireflies for the real people standing in the yard itself
    final extra = (widget.presence.totalOnline ~/ 20).clamp(0, 8);
    for (var i = 0; i < extra && flies.length < 30; i++) {
      flies.add(
        _Fly(
          anchor: Offset(
            widget.layout.size.width * (0.25 + _rng.nextDouble() * 0.5),
            widget.layout.ownCenter.dy - 40 - _rng.nextDouble() * 90,
          ),
          orbit: 10 + _rng.nextDouble() * 24,
          angle: _rng.nextDouble() * math.pi * 2,
          speed: 0.5 + _rng.nextDouble() * 0.8,
          size: 1.0 + _rng.nextDouble() * 1.0,
          alpha: 0.28 + _rng.nextDouble() * 0.4,
          twinkle: 1 + _rng.nextDouble() * 2.2,
          phase: _rng.nextDouble() * math.pi * 2,
        ),
      );
    }
    _flies = flies;
    return flies;
  }

  void _onBackgroundTap(TapUpDetails details) {
    final pos = details.localPosition;
    if (_meteorActive) {
      final head = _meteorHeadFor(size: widget.layout.size);
      if ((pos - head).distance < 52) {
        Haptics.impact();
        setState(() => _meteorHead = head);
        _chime.forward(from: 0);
        return;
      }
    }
    _scatterPoint.value = pos;
    if (!_reduceMotion) _scatter.forward(from: 0);
  }

  Offset _meteorHeadFor({required Size size}) {
    final start = Offset(size.width * 0.06, widget.layout.padding.top + 64);
    final end = Offset(size.width * 0.92, widget.layout.wallTop - 18);
    return Offset.lerp(start, end, _meteor.value)!;
  }

  void _onLanternTap(Room room, LanternSlot slot) {
    Haptics.impact();
    setState(() => _igniteAt = slot.center);
    _ignite.forward(from: 0);
    _scatterPoint.value = slot.center;
    if (!_reduceMotion) _scatter.forward(from: 0);
    Future<void>.delayed(const Duration(milliseconds: 230), () {
      if (mounted) widget.onRoomTap(room);
    });
  }

  void _onLanternLongPress(Room room, LanternSlot slot) {
    Haptics.impact();
    setState(() {
      _peekRoom = room;
      _peekSlot = slot;
    });
  }

  double _bodySizeFor(LanternSlot slot) {
    if (widget.rooms.isEmpty) return slot.bodySize;
    final maxListeners = widget.rooms.fold<int>(
      1,
      (m, r) => math.max(m, r.listenerCount),
    );
    final index = slot.index;
    final listeners = index < widget.rooms.length
        ? widget.rooms[index].listenerCount
        : 0;
    final ratio = (listeners / maxListeners).clamp(0.0, 1.0);
    if (slot.row == 0) return slot.bodySize * (0.96 + 0.08 * ratio);
    return slot.bodySize * (0.86 + 0.30 * ratio);
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    _ensurePicture();
    final flies = _reduceMotion ? const <_Fly>[] : _fliesFor();
    final size = layout.size;
    final reduce = _reduceMotion;

    final lanternWidgets = <Widget>[];
    final labelWidgets = <Widget>[];
    for (var i = 0; i < widget.rooms.length && i < layout.slots.length; i++) {
      final room = widget.rooms[i];
      final slot = layout.slots[i];
      final bodySize = _bodySizeFor(slot);
      final lanternTop = slot.center.dy - kLanternCord - bodySize * 0.56;
      final lantern = RepaintBoundary(
        child: MoonLantern(
          bodySize: bodySize,
          lit: room.isLive,
          warmth: (room.listenerCount / 1200).clamp(0.15, 1.0),
          seed: slot.index,
        ),
      );
      lanternWidgets.add(
        Positioned(
          left: slot.center.dx - bodySize / 2,
          top: lanternTop,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _onLanternTap(room, slot),
            onLongPress: () => _onLanternLongPress(room, slot),
            child: Semantics(
              button: true,
              label:
                  '${room.title}, DJ ${room.dj?.displayName ?? 'DJ'}, '
                  '${room.listenerCount} người đang nghe',
              child: reduce
                  ? lantern
                  : AnimatedBuilder(
                      animation: _sway,
                      child: lantern,
                      builder: (_, child) => Transform.rotate(
                        angle:
                            math.sin(_sway.value * math.pi * 2 + slot.phase) *
                            0.052,
                        alignment: Alignment.topCenter,
                        child: child,
                      ),
                    ),
            ),
          ),
        ),
      );
      final labelTop = lanternTop + kLanternCord + bodySize * 1.18 + 4;
      labelWidgets.add(
        Positioned(
          left: slot.center.dx - slot.labelWidth / 2,
          top: labelTop,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _onLanternTap(room, slot),
            onLongPress: () => _onLanternLongPress(room, slot),
            child: LanternLabel(
              room: room,
              width: slot.labelWidth,
              rank: widget.ranks[room.id],
              featured: slot.row == 0,
            ),
          ),
        ),
      );
    }

    // The scene paints a fixed canvas laid out from [CourtyardLayout]. Every
    // child is Positioned, so a bare Stack would shrink to zero under loose
    // constraints (a padded/centered parent, a scrollable) and the whole yard
    // would fall outside its own hit area. Pin it to the size it drew for.
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        children: [
          // ---- baked courtyard
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PicturePainter(_picture!),
                isComplex: true,
                willChange: false,
              ),
            ),
        ),

        // ---- fireflies
        if (flies.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FireflyPainter(
                    flies: flies,
                    drift: _fly,
                    scatter: _scatter,
                    point: _scatterPoint,
                    reduced: reduce,
                  ),
                ),
              ),
            ),
          ),

        // ---- meteor + chime rings
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _MeteorPainter(
                  meteor: _meteor,
                  chime: _chime,
                  active: _meteorActive,
                  head: () => _meteorHeadFor(size: size),
                  chimeOrigin: _meteorHead,
                ),
              ),
            ),
          ),
        ),

        // ---- meteor chime bonus line (local only, no server claim)
        AnimatedBuilder(
          animation: _chime,
          builder: (context, _) {
            if (_chime.value <= 0 || _chime.value >= 1) {
              return const SizedBox.shrink();
            }
            return Positioned(
              left: (_meteorHead.dx - 80).clamp(0.0, size.width - 160),
              top: _meteorHead.dy - 34 - _chime.value * 26,
              width: 160,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (1 - _chime.value).clamp(0.0, 1.0) * 0.95,
                  child: Text(
                    '✦ ánh trăng',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Playfair',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: DnkColors.goldGlow,
                      shadows: [
                        Shadow(
                          color: DnkColors.gold.withValues(alpha: 0.6),
                          blurRadius: 14,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),

        // ---- background tap surface: scatter fireflies / catch a meteor
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: _onBackgroundTap,
          ),
        ),

        // ---- followed DJs (little lit portraits above the wall)
        if (widget.following.isNotEmpty)
          Positioned(
            left: 14,
            top: layout.followRailTop,
            width: 238,
            height: 52,
            child: _FollowRail(
              following: widget.following,
              avatarUrlFor: widget.avatarUrlFor,
              onFollowTap: widget.onFollowTap,
              onOpenFollowing: widget.onOpenFollowing,
            ),
          ),

        // ---- hanging lantern rooms (bodies first, labels above everything)
        ...lanternWidgets,

        // ---- “your own lantern” ritual + overflow cluster by the gate
        Positioned(
          left: layout.ownCenter.dx - 64,
          top: layout.ownCenter.dy - kLanternCord - layout.ownSize * 0.56,
          width: 128,
          child: Center(
            child: OwnLantern(
              litToday: widget.streak.litToday,
              streak: widget.streak.streak,
              lighting: widget.lighting,
              size: layout.ownSize,
              onTap: widget.onOwnLanternTap,
            ),
          ),
        ),
        if (!widget.empty && (widget.remaining > 0 || widget.hasMore))
          Positioned(
            left: layout.clusterCenter.dx - 60,
            top: layout.clusterCenter.dy - 66,
            width: 120,
            child: Center(
              child: ClusterLantern(
                remaining: widget.remaining,
                hasMore: widget.hasMore,
                onTap: widget.onClusterTap,
              ),
            ),
          ),

        // ---- labels sit above lantern bodies, cords and fireflies
        ...labelWidgets,

        // ---- gate: tap the moon gate to open a room of your own
        Positioned.fromRect(
          rect: layout.gateRect,
          child: PressableScale(
            onTap: widget.onGateTap,
            scale: 0.97,
            child: Align(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xC708060A),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.35),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        size: 12,
                        color: DnkColors.goldBright,
                      ),
                      SizedBox(width: 3),
                      Text(
                        'Treo đèn lên sóng',
                        style: TextStyle(
                          fontFamily: 'BeVietnamPro',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // ---- ambient activity ticker
        Positioned(
          left: 20,
          right: 20,
          top: layout.tickerY - 9,
          child: CourtyardTicker(
            lines: widget.tickerLines,
            reduceMotion: reduce,
            presenceLabel: widget.presence.isEmpty
                ? null
                : '${widget.presence.totalOnline} người trong sân',
          ),
        ),

        // ---- empty / loading overlays
        if (widget.empty && !widget.loading)
          _buildEmptyState(layout.slots.first),
        if (widget.loading && widget.rooms.isEmpty) _buildLoading(),

        // ---- ignite flash
        if (_igniteAt != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _IgnitePainter(progress: _ignite, at: _igniteAt!),
                ),
              ),
            ),
          ),

        // ---- floating peek card
        if (_peekRoom != null && _peekSlot != null) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _peekRoom = null;
                _peekSlot = null;
              }),
            ),
          ),
          _buildPeek(_peekRoom!, _peekSlot!),
        ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(LanternSlot slot) {
    return Positioned(
      left: slot.center.dx - slot.labelWidth / 2,
      top: slot.center.dy - kLanternCord - slot.bodySize * 0.56 - 6,
      width: slot.labelWidth,
      child: PressableScale(
        onTap: widget.onGateTap,
        scale: 0.96,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: MoonLantern(
                bodySize: slot.bodySize + 6,
                lit: false,
                warmth: 0.2,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
              decoration: BoxDecoration(
                color: const Color(0xE608060A),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.35),
                ),
              ),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Thắp đèn mở phòng đầu tiên',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: DnkColors.goldBright,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Sân còn tối, chờ tiếng hát đầu tiên.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 9.5,
                      color: DnkColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// First paint: lantern-shaped skeletons in the slots, never a blank screen
  /// or a bare spinner.
  ///
  /// The courtyard is the whole screen, so a centred spinner leaves a large
  /// empty yard that reads as "nothing is here" rather than "it is arriving".
  /// These shimmer where the lanterns will hang, which also previews the shape
  /// of a full yard.
  Widget _buildLoading() {
    final layout = widget.layout;
    final shimmering = <Widget>[
      for (var i = 0; i < layout.slots.length; i++)
        _slotSkeleton(layout.slots[i], i),
    ];
    return Positioned.fill(
      child: Semantics(
        label: 'Đang tải phòng chờ',
        child: ExcludeSemantics(
          child: IgnorePointer(child: Stack(children: shimmering)),
        ),
      ),
    );
  }

  Widget _slotSkeleton(LanternSlot slot, int index) {
    // The featured lantern sits lower and larger than the hanging rows, so the
    // skeleton mirrors the real geometry instead of a uniform grid.
    final body = slot.bodySize;
    final top = slot.center.dy - kLanternCord - body * 0.56;
    return Positioned(
      left: slot.center.dx - slot.labelWidth / 2,
      top: top - body * 0.3,
      width: slot.labelWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShimmerBox(
            width: body * 1.15,
            height: body * 1.4,
            radius: body * 0.5,
          ),
          const SizedBox(height: 10),
          ShimmerBox(width: slot.labelWidth, height: 13, radius: 6),
          const SizedBox(height: 6),
          ShimmerBox(width: slot.labelWidth * 0.62, height: 10, radius: 5),
        ],
      ),
    );
  }

  Widget _buildPeek(Room room, LanternSlot slot) {
    final size = widget.layout.size;
    const cardWidth = 252.0;
    const estimatedHeight = 172.0;
    var left = slot.center.dx - cardWidth / 2;
    left = left.clamp(10.0, size.width - cardWidth - 10);
    var top =
        slot.center.dy -
        kLanternCord -
        slot.bodySize * 0.56 -
        estimatedHeight -
        14;
    top = top.clamp(
      widget.layout.appBarBottom + 6,
      widget.layout.contentBottom - estimatedHeight,
    );
    return Positioned(
      left: left,
      top: top,
      child: LanternPeekCard(
        room: room,
        avatarUrl: widget.avatarUrlFor(room.dj?.avatarUrl),
        width: cardWidth,
        onEnter: () {
          setState(() {
            _peekRoom = null;
            _peekSlot = null;
          });
          widget.onRoomTap(room);
        },
      ),
    );
  }
}

// ============================================================================
// Follow rail — little lit portraits of the people you follow
// ============================================================================

class _FollowRail extends StatelessWidget {
  const _FollowRail({
    required this.following,
    required this.avatarUrlFor,
    required this.onFollowTap,
    required this.onOpenFollowing,
  });

  final List<LiveFollow> following;
  final String? Function(String? raw) avatarUrlFor;
  final void Function(LiveFollow follow) onFollowTap;
  final VoidCallback onOpenFollowing;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      itemCount: following.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (context, index) {
        if (index == following.length) {
          return FadeSlideIn(
            index: index,
            child: _FollowChip(
              label: 'Theo dõi',
              onTap: onOpenFollowing,
              icon: Icons.people_alt_outlined,
            ),
          );
        }
        final follow = following[index];
        return FadeSlideIn(
          index: index,
          child: PressableScale(
            onTap: () => onFollowTap(follow),
            scale: 0.94,
            child: SizedBox(
              width: 46,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(1.6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: DnkColors.gold.withValues(alpha: 0.55),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: DnkColors.gold.withValues(alpha: 0.22),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: DnkAvatar(
                      imageUrl: avatarUrlFor(follow.user.avatarUrl),
                      initials: follow.user.initials,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    follow.user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w500,
                      color: DnkColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FollowChip extends StatelessWidget {
  const _FollowChip({
    required this.label,
    required this.onTap,
    required this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      scale: 0.94,
      child: SizedBox(
        width: 46,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 31,
              height: 31,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0x6608060A),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.3),
                ),
              ),
              child: Icon(icon, size: 15, color: DnkColors.gold),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 8.5,
                fontWeight: FontWeight.w500,
                color: DnkColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Fireflies
// ============================================================================

class _Fly {
  const _Fly({
    required this.anchor,
    required this.orbit,
    required this.angle,
    required this.speed,
    required this.size,
    required this.alpha,
    required this.twinkle,
    required this.phase,
  });

  final Offset anchor;
  final double orbit;
  final double angle;
  final double speed;
  final double size;
  final double alpha;
  final double twinkle;
  final double phase;
}

class _FireflyPainter extends CustomPainter {
  _FireflyPainter({
    required this.flies,
    required this.drift,
    required this.scatter,
    required this.point,
    required this.reduced,
  }) : super(repaint: Listenable.merge(<Listenable>[drift, scatter]));

  final List<_Fly> flies;
  final Animation<double> drift;
  final Animation<double> scatter;
  final ValueNotifier<Offset> point;
  final bool reduced;
  final Paint _dot = Paint();
  final Paint _halo = Paint()..blendMode = BlendMode.plus;

  @override
  void paint(Canvas canvas, Size size) {
    if (reduced) return;
    final t = drift.value;
    final scatterT = scatter.value;
    final impulse = scatterT > 0 && scatterT < 1
        ? math.sin(math.pi * scatterT) * (1 - scatterT * 0.35)
        : 0.0;
    final px = point.value.dx;
    final py = point.value.dy;
    for (final fly in flies) {
      final angle = fly.angle + t * math.pi * 2 * fly.speed;
      var x = fly.anchor.dx + math.cos(angle) * fly.orbit;
      var y = fly.anchor.dy + math.sin(angle) * fly.orbit * 0.62;
      if (impulse > 0) {
        final dx = x - px;
        final dy = y - py;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist < 150 && dist > 0.001) {
          final push = (1 - dist / 150) * 42 * impulse;
          x += dx / dist * push;
          y += dy / dist * push;
        }
      }
      final blink =
          0.65 + 0.35 * math.sin(t * math.pi * 2 * fly.twinkle + fly.phase);
      final alpha = (fly.alpha * blink).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(x, y);
      _halo.color = const Color(0xFFF0C983).withValues(alpha: alpha * 0.3);
      canvas.drawCircle(Offset.zero, fly.size * 3.8, _halo);
      _dot.color = DnkColors.gold.withValues(alpha: alpha);
      canvas.drawCircle(Offset.zero, fly.size, _dot);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FireflyPainter old) =>
      old.flies != flies || old.reduced != reduced;
}

// ============================================================================
// Meteor + chime
// ============================================================================

class _MeteorPainter extends CustomPainter {
  _MeteorPainter({
    required this.meteor,
    required this.chime,
    required this.active,
    required this.head,
    required this.chimeOrigin,
  }) : super(repaint: Listenable.merge(<Listenable>[meteor, chime]));

  final Animation<double> meteor;
  final Animation<double> chime;
  final bool active;
  final Offset Function() head;
  final Offset chimeOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    if (active) {
      final t = meteor.value;
      if (t > 0 && t < 1) {
        final h = head();
        final tail = Offset(
          h.dx - 140 * (0.35 + t * 0.9),
          h.dy - 54 * (0.35 + t * 0.9),
        );
        canvas.drawPath(
          Path()
            ..moveTo(tail.dx, tail.dy)
            ..lineTo(h.dx, h.dy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.6
            ..shader = LinearGradient(
              colors: [
                const Color(0x00FFE7B0),
                DnkColors.gold.withValues(alpha: 0.5),
                DnkColors.goldGlow.withValues(alpha: 0.95),
              ],
            ).createShader(Rect.fromPoints(tail, h)),
        );
        canvas.drawCircle(
          h,
          3.2,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = DnkColors.goldGlow.withValues(alpha: 0.95),
        );
        canvas.drawCircle(
          h,
          12,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                DnkColors.goldGlow.withValues(alpha: 0.38),
                const Color(0x00FFE7B0),
              ],
            ).createShader(Rect.fromCircle(center: h, radius: 12)),
        );
      }
    }
    if (chime.value > 0 && chime.value < 1) {
      final t = Curves.easeOutCubic.transform(chime.value);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = DnkColors.goldGlow.withValues(alpha: (1 - t) * 0.55);
      canvas.drawCircle(chimeOrigin, 10 + 46 * t, paint);
      canvas.drawCircle(
        chimeOrigin,
        6 + 22 * t,
        paint..color = DnkColors.gold.withValues(alpha: (1 - t) * 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MeteorPainter old) => old.active != active;
}

// ============================================================================
// Ignite flash
// ============================================================================

class _IgnitePainter extends CustomPainter {
  _IgnitePainter({required this.progress, required this.at})
    : super(repaint: progress);

  final Animation<double> progress;
  final Offset at;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress.value <= 0 || progress.value >= 1) return;
    final t = Curves.easeOutCubic.transform(progress.value);
    final radius = 12 + 70 * t;
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(alpha: (1 - t) * 0.55),
            const Color(0x00FFE7B0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(covariant _IgnitePainter old) => old.at != at;
}

// ============================================================================
// Static courtyard picture
// ============================================================================

class _PicturePainter extends CustomPainter {
  const _PicturePainter(this.picture);

  final ui.Picture picture;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPicture(picture);

  @override
  bool shouldRepaint(covariant _PicturePainter old) =>
      !identical(old.picture, picture);
}

ui.Picture _recordCourtyard(
  CourtyardLayout layout,
  DateTime now, {
  required DayPalette palette,
  required bool showCluster,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = layout.size;
  final w = size.width;
  final h = size.height;
  final rect = Rect.fromLTWH(-40, -40, w + 80, h + 80);
  final rnd = math.Random(11);

  // ---- sky — tinted by the shared day-phase palette so the courtyard drifts
  // with the real light instead of fighting it.
  canvas.drawRect(
    rect,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(palette.skyTop, DnkColors.ink, 0.18) ?? palette.skyTop,
          palette.skyMid,
          palette.skyBottom,
          Color.lerp(palette.skyBottom, DnkColors.ink, 0.35) ??
              palette.skyBottom,
        ],
        stops: const [0.0, 0.32, 0.64, 0.9],
      ).createShader(rect),
  );

  // ---- stars
  final starPaint = Paint();
  for (var i = 0; i < 110; i++) {
    final x = rnd.nextDouble() * w;
    final y = rnd.nextDouble() * (layout.wallTop + 16);
    if (y > layout.wallTop - 10) continue;
    starPaint.color = DnkColors.moon.withValues(
      alpha: 0.08 + rnd.nextDouble() * 0.5,
    );
    canvas.drawCircle(Offset(x, y), 0.4 + rnd.nextDouble() * 1.1, starPaint);
  }
  for (var i = 0; i < 8; i++) {
    final x = rnd.nextDouble() * w;
    final y = rnd.nextDouble() * (layout.wallTop - 50);
    starPaint.color = DnkColors.goldGlow.withValues(
      alpha: 0.26 + rnd.nextDouble() * 0.22,
    );
    canvas.drawCircle(Offset(x, y), 1.4, starPaint);
    canvas.drawLine(
      Offset(x - 4, y),
      Offset(x + 4, y),
      Paint()
        ..strokeWidth = 0.6
        ..color = DnkColors.goldGlow.withValues(alpha: 0.15),
    );
  }

  // ---- moon (position + phase from the real clock)
  final moon = _moonFor(size, layout.padding, now);
  canvas.drawCircle(
    moon.center,
    moon.radius * 5.0,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader =
          RadialGradient(
            colors: [
              DnkColors.moon.withValues(alpha: moon.night ? 0.20 : 0.06),
              DnkColors.goldGlow.withValues(alpha: moon.night ? 0.07 : 0.02),
              const Color(0x00000000),
            ],
          ).createShader(
            Rect.fromCircle(center: moon.center, radius: moon.radius * 5.0),
          ),
  );
  // The dark limb still reads as a moon thanks to a soft “earthshine” fill.
  final disc = Path()
    ..addOval(Rect.fromCircle(center: moon.center, radius: moon.radius));
  canvas.drawPath(
    disc,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.25, -0.3),
        radius: 0.9,
        colors: moon.night
            ? [
                Color.lerp(palette.moon, DnkColors.ink, 0.42) ?? DnkColors.ink2,
                Color.lerp(palette.moon, DnkColors.ink, 0.6) ?? DnkColors.ink,
                Color.lerp(palette.moon, DnkColors.ink, 0.74) ?? DnkColors.ink,
              ]
            : [
                Color.lerp(palette.moon, DnkColors.ink, 0.3) ?? DnkColors.ink2,
                Color.lerp(palette.moon, DnkColors.ink, 0.45) ?? DnkColors.ink2,
                Color.lerp(palette.moon, DnkColors.ink, 0.58) ?? DnkColors.ink,
              ],
      ).createShader(Rect.fromCircle(center: moon.center, radius: moon.radius)),
  );
  final crater = Paint()..color = const Color(0x1F4A5568);
  canvas.drawCircle(
    moon.center + Offset(-moon.radius * 0.3, moon.radius * 0.2),
    moon.radius * 0.2,
    crater,
  );
  canvas.drawCircle(
    moon.center + Offset(moon.radius * 0.26, -moon.radius * 0.3),
    moon.radius * 0.15,
    crater,
  );
  canvas.drawCircle(
    moon.center + Offset(moon.radius * 0.1, moon.radius * 0.45),
    moon.radius * 0.1,
    crater,
  );
  // illuminated part: the disc minus the phase shadow. A small artistic floor
  // keeps even a new moon recognisable as a moon (a thin silver crescent).
  final displayIllum = moon.illuminated.clamp(0.30, 1.0);
  {
    final shadowRadius = moon.radius * 1.04;
    final offsetX = -shadowRadius * (1 - displayIllum) * 2.0;
    final shadow = Path()
      ..addOval(
        Rect.fromCircle(
          center: moon.center + Offset(offsetX, 0),
          radius: shadowRadius,
        ),
      );
    final lit = Path.combine(PathOperation.difference, disc, shadow);
    canvas.drawPath(
      lit,
      Paint()
        ..shader =
            RadialGradient(
              center: const Alignment(-0.2, -0.35),
              radius: 0.95,
              colors: moon.night
                  ? [
                      Color.lerp(palette.moon, Colors.white, 0.55) ??
                          Colors.white,
                      palette.moon,
                      Color.lerp(palette.moon, palette.accent, 0.35) ??
                          palette.moon,
                    ]
                  : [
                      Color.lerp(palette.moon, Colors.white, 0.45) ??
                          Colors.white,
                      palette.moon,
                      Color.lerp(palette.moon, DnkColors.ink, 0.25) ??
                          palette.moon,
                    ],
            ).createShader(
              Rect.fromCircle(center: moon.center, radius: moon.radius),
            ),
    );
  }
  // a soft rim keeps even the new moon legible against the sky
  canvas.drawCircle(
    moon.center,
    moon.radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = DnkColors.goldGlow.withValues(alpha: 0.42),
  );

  // ---- haze on the horizon
  canvas.drawRect(
    Rect.fromLTWH(-40, layout.wallTop - 80, w + 80, 140),
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0x00000000),
          palette.haze.withValues(alpha: 0.12),
          const Color(0x00000000),
        ],
      ).createShader(Rect.fromLTWH(0, layout.wallTop - 80, w, 140)),
  );

  // ---- courtyard wall
  final wallRect = Rect.fromLTWH(
    -40,
    layout.wallTop,
    w + 80,
    layout.floorY - layout.wallTop + 6,
  );
  canvas.drawRect(
    wallRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF241B2C), Color(0xFF1D1626), Color(0xFF171120)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(wallRect),
  );
  canvas.drawRect(
    Rect.fromLTWH(-40, layout.wallTop - 5, w + 80, 6),
    Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF3A2C36), Color(0xFF241B24)],
      ).createShader(Rect.fromLTWH(0, layout.wallTop - 5, w, 6)),
  );
  // arched niches in the wall
  final nicheWidth = (w * 0.2).clamp(64.0, 96.0);
  final nicheHeight = math.min((layout.floorY - layout.wallTop) * 0.46, 168.0);
  for (var i = 0; i < 3; i++) {
    final cx = w * (0.17 + i * 0.33);
    final niche = Rect.fromLTWH(
      cx - nicheWidth / 2,
      layout.floorY - nicheHeight - 6,
      nicheWidth,
      nicheHeight,
    );
    final path = ArchWindow.path(
      niche.size,
      head: nicheWidth / 2,
      bottom: 0,
    ).shift(niche.topLeft);
    canvas.drawPath(
      path,
      Paint()..color = const Color(0xFF100B16).withValues(alpha: 0.55),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = DnkColors.gold.withValues(alpha: 0.08),
    );
  }

  // ---- little wooden brackets where each lantern cord meets the wall
  final bracketPaint = Paint()..color = const Color(0xFF3A2A1F);
  final bracketLight = Paint()..color = const Color(0xFF57402D);
  for (final slot in layout.slots) {
    final y = slot.center.dy - kLanternCord - slot.bodySize * 0.56;
    canvas.drawRect(
      Rect.fromLTWH(slot.center.dx - 10, y, 20, 3.4),
      bracketPaint,
    );
    canvas.drawRect(Rect.fromLTWH(slot.center.dx - 10, y, 20, 1), bracketLight);
    canvas.drawRect(
      Rect.fromLTWH(slot.center.dx - 1.4, y + 3.4, 2.8, 4),
      bracketPaint,
    );
  }

  // ---- floor / stone paving
  final floorRect = Rect.fromLTWH(
    -40,
    layout.floorY,
    w + 80,
    h - layout.floorY + 40,
  );
  canvas.drawRect(
    floorRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF1B1522), Color(0xFF120D18), Color(0xFF0B0810)],
      ).createShader(floorRect),
  );
  final joint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.7
    ..color = const Color(0xFF2E2536).withValues(alpha: 0.5);
  for (var row = 0; row < 4; row++) {
    final y = layout.floorY + 8 + row * 15.0;
    final wobble = rnd.nextDouble() * 6;
    final path = Path()
      ..moveTo(-20, y)
      ..quadraticBezierTo(w * 0.5, y + wobble - 3, w + 20, y);
    canvas.drawPath(path, joint);
  }
  for (var i = 0; i < 9; i++) {
    final x = (w / 9) * (i + 0.5) + rnd.nextDouble() * 10;
    canvas.drawLine(
      Offset(x, layout.floorY + 8 + i % 3 * 8),
      Offset(x + (rnd.nextDouble() - 0.5) * 8, layout.floorY + 48),
      joint,
    );
  }

  // ---- still water pool in front of the gate
  final pool = Rect.fromCenter(
    center: Offset(w / 2, layout.floorY + 26),
    width: w * 0.64,
    height: 32,
  );
  canvas.drawOval(
    pool,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0D1220), Color(0xFF080A12)],
      ).createShader(pool),
  );
  canvas.drawOval(
    pool,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = DnkColors.moon.withValues(alpha: 0.14),
  );
  final moonReflect = Rect.fromCenter(
    center: Offset(w / 2 + (moon.center.dx - w / 2) * 0.22, layout.floorY + 26),
    width: 10,
    height: 26,
  );
  canvas.drawOval(
    moonReflect,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          DnkColors.moon.withValues(alpha: 0.26),
          DnkColors.goldGlow.withValues(alpha: 0.10),
          const Color(0x00FFE7B0),
        ],
      ).createShader(moonReflect),
  );

  // ---- moon gate + posts
  _paintGate(canvas, layout);
  _paintPost(canvas, Offset(layout.ownCenter.dx, layout.floorY));
  if (showCluster) {
    _paintPost(canvas, Offset(layout.clusterCenter.dx, layout.floorY));
  }

  // ---- vignette + top scrim
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, 0.12),
        radius: 0.95,
        colors: [const Color(0x00000000), const Color(0x99000000)],
        stops: const [0.42, 1.0],
      ).createShader(rect),
  );
  canvas.drawRect(
    Rect.fromLTWH(-40, -40, w + 80, layout.appBarBottom + 34),
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          DnkColors.ink.withValues(alpha: 0.78),
          DnkColors.ink.withValues(alpha: 0.32),
          const Color(0x00000000),
        ],
        stops: const [0.0, 0.72, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, layout.appBarBottom + 34)),
  );

  return recorder.endRecording();
}

void _paintGate(Canvas canvas, CourtyardLayout layout) {
  final gate = layout.gateRect;
  final path = ArchWindow.path(
    gate.size,
    head: gate.width / 2,
    bottom: 0,
  ).shift(gate.topLeft);

  canvas.save();
  canvas.clipPath(path);
  canvas.drawRect(
    gate,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF3A2A20), Color(0xFF20151A)],
      ).createShader(gate),
  );
  canvas.drawRect(
    gate,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        center: const Alignment(0, 0.55),
        radius: 0.85,
        colors: [
          DnkColors.goldGlow.withValues(alpha: 0.34),
          DnkColors.gold.withValues(alpha: 0.13),
          const Color(0x00000000),
        ],
      ).createShader(gate),
  );
  canvas.restore();

  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..color = const Color(0xFF3C2E27),
  );
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = DnkColors.gold.withValues(alpha: 0.22),
  );
  canvas.drawRect(
    Rect.fromLTWH(gate.left - 10, layout.floorY, gate.width + 20, 5),
    Paint()..color = const Color(0xFF261C20),
  );
  canvas.drawRect(
    Rect.fromLTWH(gate.left - 4, layout.floorY + 5, gate.width + 8, 3),
    Paint()..color = const Color(0xFF1C1419),
  );
  for (final side in [-1, 1]) {
    final x = layout.size.width / 2 + side * (gate.width / 2 + 16);
    canvas.drawRect(
      Rect.fromLTWH(x - 3, layout.floorY - 18, 6, 18),
      Paint()..color = const Color(0xFF2E2429),
    );
    canvas.drawCircle(
      Offset(x, layout.floorY - 20),
      3,
      Paint()
        ..blendMode = BlendMode.plus
        ..color = DnkColors.goldGlow.withValues(alpha: 0.5),
    );
  }
}

void _paintPost(Canvas canvas, Offset base) {
  final postTop = base.dy - 70;
  canvas.drawRect(
    Rect.fromLTWH(base.dx - 2, postTop, 4, 70),
    Paint()..color = const Color(0xFF2B211C),
  );
  canvas.drawRect(
    Rect.fromLTWH(base.dx - 12, postTop, 24, 3),
    Paint()..color = const Color(0xFF3B2C22),
  );
  canvas.drawRect(
    Rect.fromLTWH(base.dx - 6, base.dy - 5, 12, 5),
    Paint()..color = const Color(0xFF241B1A),
  );
}
