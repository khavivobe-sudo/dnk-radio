import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart' show RankingUserEntry;
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../common/dnk_ui.dart';
import '../common/motion.dart';
import '../live/live_pro_api.dart';
import 'lobby_backdrop_art.dart';

export 'lobby_backdrop_art.dart';
export 'lobby_featured_strip.dart';
export 'lobby_room_card.dart';

/// Facade widgets of the lobby (Home): hero carousel, live-now rail, category
/// tiles, weekly DJ rail, section titles, the sticky filter bar and the
/// inviting empty state. Everything here is presentational — data and actions
/// come in from `HomePage`, and nothing is invented: a block with no real data
/// simply does not render (the brand card is the only “no data” hero).

bool _reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

const TextStyle _kBody = TextStyle(fontFamily: 'BeVietnamPro', color: DnkColors.textPrimary);

String _compact(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

// ======================================================================
// Section title with gold hairline
// ======================================================================
class LobbySectionTitle extends StatelessWidget {
  const LobbySectionTitle({super.key, required this.title, this.subtitle, this.trailing, this.icon});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 10, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxTitleWidth = (constraints.maxWidth - (trailing != null ? 108 : 54)).clamp(140.0, constraints.maxWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: DnkColors.goldBright),
                const SizedBox(width: 7),
              ],
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxTitleWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _kBody.copyWith(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _kBody.copyWith(fontSize: 11, color: DnkColors.textTertiary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [DnkColors.gold.withValues(alpha: 0.5), DnkColors.gold.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
              if (trailing != null) trailing! else const SizedBox(width: 6),
            ],
          );
        },
      ),
    );
  }
}

// ======================================================================
// Painters: arch window scene + fireflies
// ======================================================================
class LobbyFly {
  const LobbyFly(this.x, this.y, this.r, this.phase, this.speed);
  final double x, y, r, phase, speed;
}

List<LobbyFly> _makeFlies(int n, int seed) {
  final rnd = math.Random(seed);
  return [
    for (var i = 0; i < n; i++)
      LobbyFly(rnd.nextDouble(), rnd.nextDouble(), 0.9 + rnd.nextDouble() * 1.6, rnd.nextDouble() * 6.28,
          0.6 + rnd.nextDouble() * 0.9),
  ];
}

/// Warm arch-window scene: arch frame + glow, optional moon and shooting star,
/// drifting fireflies. [t] is a looping 0..1 clock (static when null).
class LobbyArchScenePainter extends CustomPainter {
  LobbyArchScenePainter({
    required this.flies,
    this.clock,
    this.archRect,
    this.moon = true,
    this.shootingStar = false,
  }) : super(repaint: clock);

  final List<LobbyFly> flies;
  final Animation<double>? clock;
  final Rect? archRect;
  final bool moon;
  final bool shootingStar;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0.35;
    final rect = archRect ?? Rect.fromLTWH(size.width * 0.5 - 60, size.height * 0.1, 120, size.height * 0.8);
    final r = rect.width / 2;
    final arch = Path()
      ..moveTo(rect.left, rect.bottom)
      ..lineTo(rect.left, rect.top + r)
      ..arcToPoint(Offset(rect.right, rect.top + r), radius: Radius.circular(r))
      ..lineTo(rect.right, rect.bottom)
      ..close();

    // window light
    canvas.drawPath(
      arch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFFFFE7B0).withValues(alpha: 0.5 + 0.08 * math.sin(t * 6.28)),
            const Color(0xFFD4A24C).withValues(alpha: 0.28),
            const Color(0xFF3A2410).withValues(alpha: 0.2),
          ],
        ).createShader(rect),
    );
    // Zero-blur layered warm outer arch halo (replaces per-frame MaskFilter.blur)
    final glowOuter = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..color = DnkColors.gold.withValues(alpha: 0.055);
    canvas.drawPath(arch, glowOuter);
    glowOuter
      ..strokeWidth = 6
      ..color = DnkColors.gold.withValues(alpha: 0.11);
    canvas.drawPath(arch, glowOuter);
    // frame + mullions
    final frame = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = DnkColors.goldBright.withValues(alpha: 0.85);
    canvas.drawPath(arch, frame);
    final thin = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = DnkColors.gold.withValues(alpha: 0.5);
    canvas.drawLine(Offset(rect.center.dx, rect.top), Offset(rect.center.dx, rect.bottom), thin);
    canvas.drawLine(Offset(rect.left, rect.top + r + rect.height * 0.22),
        Offset(rect.right, rect.top + r + rect.height * 0.22), thin);
    canvas.drawArc(Rect.fromCircle(center: Offset(rect.center.dx, rect.top + r), radius: r * 0.62), math.pi, math.pi,
        false, thin);

    if (moon) {
      final c = Offset(rect.right + r * 0.55, rect.top + r * 0.5);
      final haloR = r * 0.56;
      canvas.drawCircle(
        c,
        haloR,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              DnkColors.moon.withValues(alpha: 0.22),
              DnkColors.moon.withValues(alpha: 0.06),
              Colors.transparent,
            ],
            stops: const [0.0, 0.52, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: haloR)),
      );
      canvas.drawCircle(c, r * 0.17, Paint()..color = DnkColors.moon.withValues(alpha: 0.92));
      canvas.drawCircle(c.translate(r * 0.07, -r * 0.03), r * 0.15, Paint()..color = const Color(0xFF14101C));
    }

    if (shootingStar) {
      final p = ((t * 1.0) % 1.0);
      if (p < 0.4) {
        final k = p / 0.4;
        final head = Offset(size.width * (0.95 - 0.5 * k), size.height * (0.04 + 0.4 * k));
        final tail = head.translate(46, -26);
        canvas.drawLine(
          head,
          tail,
          Paint()
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..shader = LinearGradient(colors: [
              Colors.white.withValues(alpha: 0.9 * (1 - k)),
              Colors.white.withValues(alpha: 0),
            ]).createShader(Rect.fromPoints(head, tail)),
        );
      }
    }

    final flyHaloPaint = Paint()..blendMode = BlendMode.plus;
    final flyCorePaint = Paint();
    for (final f in flies) {
      final a = t * 6.28 * f.speed + f.phase;
      final dx = math.sin(a) * 9;
      final dy = math.cos(a * 0.8) * 7 - (t * 14 * f.speed) % 14;
      final pos = Offset(f.x * size.width + dx, ((f.y * size.height + dy) % size.height + size.height) % size.height);
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(a * 2.2));
      // Layered zero-blur firefly bloom (zero MaskFilter.blur in per-frame loop!)
      flyHaloPaint.color = DnkColors.goldGlow.withValues(alpha: 0.07 * tw);
      canvas.drawCircle(pos, f.r * 3.8, flyHaloPaint);
      flyHaloPaint.color = DnkColors.goldGlow.withValues(alpha: 0.16 * tw);
      canvas.drawCircle(pos, f.r * 2.1, flyHaloPaint);
      flyCorePaint.color = DnkColors.goldGlow.withValues(alpha: 0.88 * tw);
      canvas.drawCircle(pos, f.r * 0.8, flyCorePaint);
    }
  }

  @override
  bool shouldRepaint(covariant LobbyArchScenePainter old) =>
      old.moon != moon || old.archRect != archRect || old.shootingStar != shootingStar;
}

/// Looping 0..1 clock widget that gives a painter an animation, or a still
/// frame under reduce-motion.
class LobbyAnimatedScene extends StatefulWidget {
  const LobbyAnimatedScene({
    super.key,
    this.archRect,
    this.moon = true,
    this.shootingStar = false,
    this.flyCount = 14,
    this.period = const Duration(seconds: 14),
  });

  final Rect? archRect;
  final bool moon;
  final bool shootingStar;
  final int flyCount;
  final Duration period;

  @override
  State<LobbyAnimatedScene> createState() => _LobbyAnimatedSceneState();

}

class _LobbyAnimatedSceneState extends State<LobbyAnimatedScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);
  late final List<LobbyFly> _flies = _makeFlies(widget.flyCount, 7);
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = _reduceMotion(context);
    if (still && _running) {
      _c.stop();
      _running = false;
    } else if (!still && !_running) {
      _c.repeat();
      _running = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: LobbyArchScenePainter(
            flies: _flies,
            clock: _reduceMotion(context) ? null : _c,
            archRect: widget.archRect,
            moon: widget.moon,
            shootingStar: widget.shootingStar,
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Avatar + cover helpers
// ======================================================================
class LobbyAvatar extends StatelessWidget {
  const LobbyAvatar({super.key, required this.user, this.size = 28, this.ring = false});

  final User? user;
  final double size;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final u = user;
    final url = u == null ? null : context.api.absoluteUrl(u.avatarUrl);
    Widget inner = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: (url == null || url.isEmpty)
            ? DecoratedBox(
                decoration: const BoxDecoration(gradient: DnkColors.goldGradient),
                child: Center(
                  child: Text(
                    u?.initials ?? '?',
                    style: _kBody.copyWith(
                        fontSize: size * 0.4, fontWeight: FontWeight.w800, color: DnkColors.textOnGold),
                  ),
                ),
              )
            : RemoteImage(url: url, fit: BoxFit.cover, fallbackIcon: Icons.person_rounded),
      ),
    );
    if (ring) {
      inner = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: DnkColors.live, width: 1.6),
        ),
        child: inner,
      );
    }
    return inner;
  }
}

/// Cover art for a room/show, or a deterministic warm gradient when none.
class LobbyCover extends StatelessWidget {
  const LobbyCover({super.key, required this.seed, this.url});

  final String seed;
  final String? url;

  static const List<List<Color>> _palettes = [
    [Color(0xFF3A1E4D), Color(0xFF8A4B2A)],
    [Color(0xFF1B2A4D), Color(0xFF7A3F5C)],
    [Color(0xFF33203F), Color(0xFFB5773F)],
    [Color(0xFF16323A), Color(0xFF6B4A8E)],
    [Color(0xFF3B1F2B), Color(0xFFC07A4A)],
  ];

  @override
  Widget build(BuildContext context) {
    final u = (url ?? '').trim();
    if (u.isNotEmpty) {
      return RemoteImage(url: u, fit: BoxFit.cover, fallbackIcon: Icons.graphic_eq_rounded);
    }
    final p = _palettes[seed.hashCode.abs() % _palettes.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: p),
      ),
      child: CustomPaint(
        painter: _CoverMotifPainter(),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CoverMotifPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.52);
    final r = size.shortestSide * 0.42;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            DnkColors.goldGlow.withValues(alpha: 0.16),
            DnkColors.gold.withValues(alpha: 0.05),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    final wavePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..color = DnkColors.goldBright.withValues(alpha: 0.24);
    for (var i = 0; i < 3; i++) {
      final radius = r * (0.34 + i * 0.24);
      canvas.drawCircle(center, radius, wavePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _ArchClipper extends CustomClipper<Path> {
  const _ArchClipper();
  @override
  Path getClip(Size s) {
    final r = s.width / 2;
    return Path()
      ..moveTo(0, s.height)
      ..lineTo(0, r)
      ..arcToPoint(Offset(s.width, r), radius: Radius.circular(r))
      ..lineTo(s.width, s.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

class LobbyArchPicture extends StatelessWidget {
  const LobbyArchPicture({super.key, required this.child, this.width = 96, this.height = 130});
  final Widget child;
  final double width, height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipPath(clipper: const _ArchClipper(), child: child),
          IgnorePointer(
            child: CustomPaint(painter: _ArchOutlinePainter()),
          ),
        ],
      ),
    );
  }
}

class _ArchOutlinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2;
    final p = Path()
      ..moveTo(0, s.height)
      ..lineTo(0, r)
      ..arcToPoint(Offset(s.width, r), radius: Radius.circular(r))
      ..lineTo(s.width, s.height);
    canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..shader = DnkColors.goldGradient.createShader(Offset.zero & s));
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class LobbyLivePill extends StatelessWidget {
  const LobbyLivePill({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: compact ? 2 : 3),
      decoration: BoxDecoration(
        gradient: DnkColors.liveGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: DnkColors.live.withValues(alpha: 0.55), blurRadius: 10, spreadRadius: 0.5)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulsingLiveDot(size: compact ? 4 : 5, color: Colors.white),
          const SizedBox(width: 4),
          Text('LIVE',
              style: _kBody.copyWith(
                  fontSize: compact ? 8.5 : 9.5, fontWeight: FontWeight.w900, letterSpacing: 0.8, color: Colors.white)),
        ],
      ),
    );
  }
}

class _GoldButton extends StatelessWidget {
  const _GoldButton({required this.label, required this.onTap, this.icon});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      container: true,
      label: label,
      child: PressableScale(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            gradient: DnkColors.goldGradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.35), blurRadius: 12)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 14, color: DnkColors.textOnGold), const SizedBox(width: 5)],
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: _kBody.copyWith(fontSize: 12, fontWeight: FontWeight.w800, color: DnkColors.textOnGold))),
            ],
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Hero carousel
// ======================================================================
class LobbyHeroCarousel extends StatefulWidget {
  const LobbyHeroCarousel({
    super.key,
    this.topRoom,
    this.nextShow,
    this.topDj,
    this.remindBusy = false,
    required this.onOpenRoom,
    required this.onToggleRemind,
    required this.onOpenProfile,
    required this.onCreateRoom,
    this.onOpenSearch,
  });

  final Room? topRoom;
  final ScheduledRoom? nextShow;
  final RankingUserEntry? topDj;
  final bool remindBusy;
  final ValueChanged<Room> onOpenRoom;
  final ValueChanged<ScheduledRoom> onToggleRemind;
  final ValueChanged<User> onOpenProfile;
  final VoidCallback onCreateRoom;
  final VoidCallback? onOpenSearch;

  static const double height = 196;

  @override
  State<LobbyHeroCarousel> createState() => _LobbyHeroCarouselState();
}

class _LobbyHeroCarouselState extends State<LobbyHeroCarousel> {
  final PageController _page = PageController(viewportFraction: 0.92);
  final ValueNotifier<int> _index = ValueNotifier<int>(0);
  Timer? _timer;
  int _count = 0;

  List<Widget> _pages() {
    final out = <Widget>[];
    final room = widget.topRoom;
    if (room != null) out.add(_LiveHero(room: room, onOpen: () => widget.onOpenRoom(room)));
    final show = widget.nextShow;
    if (show != null) {
      out.add(_ShowHero(show: show, busy: widget.remindBusy, onToggle: () => widget.onToggleRemind(show)));
    }
    final dj = widget.topDj;
    if (dj != null) out.add(_DjHero(entry: dj, onOpen: () => widget.onOpenProfile(dj.user)));
    if (out.isEmpty) {
      out.add(_BrandHero(onCreate: widget.onCreateRoom, onSearch: widget.onOpenSearch));
    }
    return out;
  }

  void _arm() {
    _timer?.cancel();
    if (_count < 2 || _reduceMotion(context)) return;
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !_page.hasClients || _count < 2) return;
      final next = (_index.value + 1) % _count;
      _page.animateToPage(next, duration: const Duration(milliseconds: 520), curve: Curves.easeOutCubic);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _arm();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    _index.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages();
    if (pages.length != _count) {
      _count = pages.length;
      if (_index.value >= _count) _index.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _arm();
      });
    }
    return Column(
      children: [
        SizedBox(
          height: LobbyHeroCarousel.height,
          child: PageView.builder(
            controller: _page,
            itemCount: pages.length,
            onPageChanged: (i) => _index.value = i,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: pages[i],
            ),
          ),
        ),
        if (pages.length > 1) ...[
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: _index,
            builder: (context, v, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == v ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: i == v ? DnkColors.gold : DnkColors.textTertiary.withValues(alpha: 0.4),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _HeroShell extends StatelessWidget {
  const _HeroShell({required this.child, this.background, this.onTap, this.semantics});
  final Widget child;
  final Widget? background;
  final VoidCallback? onTap;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: semantics,
      child: PressableScale(
        onTap: onTap,
        scale: 0.985,
        child: RepaintBoundary(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.38)),
              boxShadow: [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.12), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(21),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  background ??
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF2A1838), Color(0xFF120C1A)],
                          ),
                        ),
                      ),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 14, 14, 14), child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroEyebrow extends StatelessWidget {
  const _HeroEyebrow(this.text, {this.icon});
  final String text;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 12, color: DnkColors.goldBright), const SizedBox(width: 5)],
        Flexible(
          child: Text(text.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _kBody.copyWith(
                  fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: DnkColors.goldBright)),
        ),
      ],
    );
  }
}

class _LiveHero extends StatelessWidget {
  const _LiveHero({required this.room, required this.onOpen});
  final Room room;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return _HeroShell(
      onTap: onOpen,
      semantics: 'Nổi bật: phòng ${room.title}, ${room.listenerCount} người đang nghe',
      background: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(opacity: 0.55, child: LobbyCover(seed: room.id, url: room.coverUrl)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [DnkColors.ink.withValues(alpha: 0.92), DnkColors.ink.withValues(alpha: 0.55), Colors.transparent],
                stops: const [0, 0.55, 1],
              ),
            ),
          ),
          const LobbyAnimatedScene(moon: false, flyCount: 8, archRect: null),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const LobbyLivePill(),
                  const SizedBox(width: 8),
                  const Flexible(child: _HeroEyebrow('Nổi bật hôm nay')),
                ]),
                const Spacer(),
                Text(room.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _kBody.copyWith(fontSize: 20, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.4)),
                const SizedBox(height: 6),
                Row(children: [
                  LobbyAvatar(user: room.dj, size: 20),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${room.dj?.displayName ?? 'DJ'}${topic.isEmpty ? '' : ' · ${LiveCategories.labelOf(topic)}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _kBody.copyWith(fontSize: 12, color: DnkColors.textSecondary),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  const Icon(Icons.headphones_rounded, size: 14, color: DnkColors.goldBright),
                  const SizedBox(width: 4),
                  Flexible(child: Text('${_compact(room.listenerCount)} đang nghe', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: _kBody.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: DnkColors.goldBright))),
                  const SizedBox(width: 8),
                  _GoldButton(label: 'Vào phòng', icon: Icons.play_arrow_rounded, onTap: onOpen),
                ]),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Align(
            alignment: Alignment.bottomCenter,
            child: LobbyArchPicture(
              width: 84,
              height: 128,
              child: LobbyCover(seed: room.id, url: room.coverUrl),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowHero extends StatelessWidget {
  const _ShowHero({required this.show, required this.busy, required this.onToggle});
  final ScheduledRoom show;
  final bool busy;
  final VoidCallback onToggle;

  String _when() {
    final d = show.scheduledAt;
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final sameDay = d.year == now.year && d.month == now.month && d.day == now.day;
    final tomorrow = now.add(const Duration(days: 1));
    final isTomorrow = d.year == tomorrow.year && d.month == tomorrow.month && d.day == tomorrow.day;
    final day = sameDay ? 'Hôm nay' : isTomorrow ? 'Ngày mai' : '${two(d.day)}/${two(d.month)}';
    return '$day · ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return _HeroShell(
      semantics: 'Sắp lên sóng: ${show.title}',
      background: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF241A3C), Color(0xFF3A2312)],
              ),
            ),
          ),
          const LobbyAnimatedScene(moon: true, flyCount: 10),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _HeroEyebrow('Sắp lên sóng', icon: Icons.schedule_rounded),
          const Spacer(),
          Text(show.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _kBody.copyWith(fontSize: 20, fontWeight: FontWeight.w800, height: 1.15, letterSpacing: -0.4)),
          const SizedBox(height: 6),
          Row(children: [
            LobbyAvatar(user: show.dj, size: 20),
            const SizedBox(width: 6),
            Flexible(
              child: Text('${show.dj?.displayName ?? 'DNK'} · ${show.categoryLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _kBody.copyWith(fontSize: 12, color: DnkColors.textSecondary)),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: DnkColors.gold.withValues(alpha: 0.4)),
                ),
                child: Text(_when(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _kBody.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, color: DnkColors.goldBright)),
              ),
            ),
            const SizedBox(width: 8),
            _GoldButton(
              label: busy ? '...' : (show.subscribedByMe ? 'Đã nhắc' : 'Nhắc tôi'),
              icon: show.subscribedByMe ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
              onTap: busy ? null : onToggle,
            ),
          ]),
        ],
      ),
    );
  }
}

class _DjHero extends StatelessWidget {
  const _DjHero({required this.entry, required this.onOpen});
  final RankingUserEntry entry;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final u = entry.user;
    return _HeroShell(
      onTap: onOpen,
      semantics: 'DJ nổi bật tuần: ${u.displayName}',
      background: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF3A2712), Color(0xFF1A1124)],
              ),
            ),
          ),
          const LobbyAnimatedScene(moon: false, flyCount: 12),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _HeroEyebrow('DJ của tuần', icon: Icons.emoji_events_rounded),
                const Spacer(),
                Text(u.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _kBody.copyWith(fontSize: 22, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -0.4)),
                const SizedBox(height: 6),
                Text(
                  entry.diamonds > 0
                      ? 'Hạng ${entry.rank} · ${_compact(entry.diamonds)} kim cương nhận được'
                      : 'Hạng ${entry.rank} tuần này',
                  maxLines: 2,
                  style: _kBody.copyWith(fontSize: 12, color: DnkColors.textSecondary),
                ),
                const SizedBox(height: 10),
                _GoldButton(label: 'Xem trang cá nhân', icon: Icons.person_rounded, onTap: onOpen),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Align(
            alignment: Alignment.bottomCenter,
            child: LobbyArchPicture(
              width: 90,
              height: 134,
              child: Container(
                color: DnkColors.surface2,
                alignment: Alignment.center,
                child: LobbyAvatar(user: u, size: 90),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandHero extends StatelessWidget {
  const _BrandHero({required this.onCreate, this.onSearch});
  final VoidCallback onCreate;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    return _HeroShell(
      onTap: onCreate,
      semantics: 'Chào mừng đến DNK Radio',
      background: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2B1A3A), Color(0xFF0F0A16)],
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, c) => LobbyAnimatedScene(
              shootingStar: true,
              flyCount: 16,
              archRect: Rect.fromLTWH(c.maxWidth - 130, 22, 92, c.maxHeight - 22),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _HeroEyebrow('Ngôi nhà âm nhạc', icon: Icons.nights_stay_rounded),
          const Spacer(),
          FractionallySizedBox(
            widthFactor: 0.64,
            child: Text('Mở sóng đầu tiên, mời cả nhà cùng nghe',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: _kBody.copyWith(fontSize: 19, fontWeight: FontWeight.w800, height: 1.18, letterSpacing: -0.4)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            _GoldButton(label: 'Mở phòng Live đầu tiên', icon: Icons.mic_rounded, onTap: onCreate),
          ]),
        ],
      ),
    );
  }
}

// ======================================================================
// Live-now rail
// ======================================================================
class LobbyLiveNowRail extends StatelessWidget {
  const LobbyLiveNowRail({super.key, required this.rooms, required this.onOpen});
  final List<Room> rooms;
  final ValueChanged<Room> onOpen;

  @override
  Widget build(BuildContext context) {
    if (rooms.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 196,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: rooms.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _LiveNowCard(room: rooms[i], onTap: () => onOpen(rooms[i])),
      ),
    );
  }
}

class _LiveNowCard extends StatelessWidget {
  const _LiveNowCard({required this.room, required this.onTap});
  final Room room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final topic = (room.topic ?? '').trim();
    return Semantics(
      button: true,
      label: 'Phòng ${room.title}, ${room.listenerCount} người nghe',
      excludeSemantics: true,
      child: PressableScale(
        onTap: onTap,
        scale: 0.97,
        child: RepaintBoundary(
          child: Container(
            width: 148,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.3)),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LobbyCover(seed: room.id, url: room.coverUrl),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, DnkColors.ink.withValues(alpha: 0.4), DnkColors.ink.withValues(alpha: 0.95)],
                        stops: const [0.25, 0.6, 1],
                      ),
                    ),
                  ),
                  const Positioned(top: 9, left: 9, child: LobbyLivePill(compact: true)),
                  Positioned(
                    top: 9,
                    right: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        WaveEqualizer(height: 9, barCount: 3, barWidth: 2, gap: 1.6, color: DnkColors.goldBright, animate: !_reduceMotion(context)),
                        const SizedBox(width: 4),
                        Text(_compact(room.listenerCount),
                            style: _kBody.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: DnkColors.goldBright)),
                      ]),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(children: [
                          LobbyAvatar(user: room.dj, size: 24, ring: true),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(room.dj?.displayName ?? 'DJ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _kBody.copyWith(fontSize: 10.5, color: DnkColors.textSecondary)),
                          ),
                        ]),
                        const SizedBox(height: 5),
                        Text(room.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _kBody.copyWith(fontSize: 13, fontWeight: FontWeight.w800, height: 1.15)),
                        if (topic.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: DnkColors.gold.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.35), width: 0.6),
                            ),
                            child: Text(LiveCategories.labelOf(topic),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _kBody.copyWith(fontSize: 9, fontWeight: FontWeight.w700, color: DnkColors.goldBright)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Category tiles (2 rows, horizontal scroll)
// ======================================================================
class LobbyCategoryTiles extends StatelessWidget {
  const LobbyCategoryTiles({super.key, required this.selected, required this.onSelect});
  final String? selected;
  final ValueChanged<String?> onSelect;

  static const Map<String, (IconData, List<Color>)> _style = {
    'tam_su': (Icons.nightlight_round, [Color(0xFF3B2A6B), Color(0xFF1E1536)]),
    'acoustic': (Icons.music_note_rounded, [Color(0xFF7A4A1E), Color(0xFF2E1B0C)]),
    'bolero': (Icons.favorite_rounded, [Color(0xFF7A2A44), Color(0xFF2E1020)]),
    'nhac_co_phong': (Icons.temple_buddhist_rounded, [Color(0xFF1F5A52), Color(0xFF0E2824)]),
    'chua_lanh': (Icons.spa_rounded, [Color(0xFF2E6A5A), Color(0xFF12302A)]),
    'ke_chuyen_ma': (Icons.auto_stories_rounded, [Color(0xFF4A2A5A), Color(0xFF1A0F22)]),
    'chill': (Icons.headphones_rounded, [Color(0xFF2A4A7A), Color(0xFF101C30)]),
    'hoc_bai': (Icons.menu_book_rounded, [Color(0xFF6A5A1E), Color(0xFF2A240C)]),
    'lgbt': (Icons.diversity_1_rounded, [Color(0xFF7A3A6A), Color(0xFF2A1226)]),
    'khac': (Icons.grid_view_rounded, [Color(0xFF3E3450), Color(0xFF1A1522)]),
  };

  @override
  Widget build(BuildContext context) {
    final cats = LiveCategories.all;
    final cols = (cats.length / 2).ceil();
    const tileW = 112.0;
    const tileH = 62.0;
    return SizedBox(
      height: tileH * 2 + 10,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: cols,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, col) {
          return Column(
            children: [
              for (var row = 0; row < 2; row++)
                if (col * 2 + row < cats.length) ...[
                  if (row == 1) const SizedBox(height: 10),
                  _CategoryTile(
                    category: cats[col * 2 + row],
                    selected: selected == cats[col * 2 + row].code,
                    width: tileW,
                    height: tileH,
                    onTap: () => onSelect(selected == cats[col * 2 + row].code ? null : cats[col * 2 + row].code),
                  ),
                ],
            ],
          );
        },
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.selected,
    required this.width,
    required this.height,
    required this.onTap,
  });
  final LiveCategory category;
  final bool selected;
  final double width, height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final st = LobbyCategoryTiles._style[category.code] ?? LobbyCategoryTiles._style['khac']!;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Chủ đề ${category.label}',
      excludeSemantics: true,
      child: PressableScale(
        onTap: onTap,
        scale: 0.96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: width,
          height: height,
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: st.$2),
            border: Border.all(
              color: selected ? DnkColors.goldBright : DnkColors.gold.withValues(alpha: 0.18),
              width: selected ? 1.6 : 1,
            ),
            boxShadow: selected ? [BoxShadow(color: DnkColors.gold.withValues(alpha: 0.35), blurRadius: 12)] : null,
          ),
          child: Stack(
            children: [
              Positioned(
                right: -2,
                bottom: -4,
                child: Icon(st.$1, size: 34, color: Colors.white.withValues(alpha: 0.16)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(st.$1, size: 17, color: selected ? DnkColors.goldBright : DnkColors.goldGlow),
                  Text(category.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _kBody.copyWith(fontSize: 11, fontWeight: FontWeight.w800, height: 1.1)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Weekly DJ rail
// ======================================================================
class LobbyDjRail extends StatelessWidget {
  const LobbyDjRail({super.key, required this.entries, required this.onOpen});
  final List<RankingUserEntry> entries;
  final ValueChanged<User> onOpen;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final e = entries[i];
          final medal = switch (e.rank) {
            1 => const Color(0xFFF0CE8E),
            2 => const Color(0xFFC9CED8),
            3 => const Color(0xFFD39A6A),
            _ => null,
          };
          return Semantics(
            button: true,
            label: 'DJ ${e.user.displayName}, hạng ${e.rank}',
            excludeSemantics: true,
            child: PressableScale(
              onTap: () => onOpen(e.user),
              child: SizedBox(
                width: 68,
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: medal != null ? LinearGradient(colors: [medal, DnkColors.goldDeep]) : null,
                            border: medal == null ? Border.all(color: DnkColors.border) : null,
                          ),
                          child: LobbyAvatar(user: e.user, size: 56),
                        ),
                        if (medal != null)
                          Positioned(
                            right: -3,
                            bottom: -3,
                            child: Container(
                              width: 20,
                              height: 20,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: medal,
                                border: Border.all(color: DnkColors.ink, width: 1.5),
                              ),
                              child: Text('${e.rank}',
                                  style: _kBody.copyWith(fontSize: 10, fontWeight: FontWeight.w900, color: DnkColors.textOnGold)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(e.user.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: _kBody.copyWith(fontSize: 11, fontWeight: FontWeight.w700)),
                    if (e.diamonds > 0)
                      Text('${_compact(e.diamonds)} 💎',
                          style: _kBody.copyWith(fontSize: 9.5, color: DnkColors.textTertiary)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ======================================================================
// Sticky velvet-glass filter & sort bar (header + category pills + segmented sort)
// ======================================================================
class LobbyFilterBarDelegate extends SliverPersistentHeaderDelegate {
  LobbyFilterBarDelegate({
    required this.topPadding,
    required this.selectedTopic,
    required this.selectedSort,
    required this.sortOptions,
    required this.onTopic,
    required this.onSort,
    this.liveCount = 0,
    this.onlineCount = 0,
    this.onRefresh,
    this.isGrid = false,
    this.onToggleGrid,
  });

  /// Pinned title strip data ("Phòng Live đang mở" stays put while the list scrolls).
  final int liveCount;
  final int onlineCount;
  final VoidCallback? onRefresh;
  final bool isGrid;
  final VoidCallback? onToggleGrid;

  /// Space under the pinned app bar is handled by the sliver stacking; this is
  /// only extra breathing room.
  final double topPadding;
  final String? selectedTopic;
  final String selectedSort;
  final List<({String code, String label})> sortOptions;
  final ValueChanged<String?> onTopic;
  final ValueChanged<String> onSort;

  static const double extent = 128;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  IconData _sortIcon(String code) => switch (code) {
        'popular' => Icons.local_fire_department_rounded,
        'new' => Icons.auto_awesome_rounded,
        'listeners' => Icons.headphones_rounded,
        _ => Icons.tune_rounded,
      };

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: overlapsContent ? 16 : 10,
          sigmaY: overlapsContent ? 16 : 10,
        ),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: overlapsContent
                  ? [
                      const Color(0xFF0B0714).withValues(alpha: 0.90),
                      const Color(0xFF110C1D).withValues(alpha: 0.88),
                    ]
                  : [
                      const Color(0xFF0C0815).withValues(alpha: 0.62),
                      const Color(0xFF100A1B).withValues(alpha: 0.44),
                    ],
            ),
            border: Border(
              top: BorderSide(
                color: const Color(0xFFFFF4D8).withValues(alpha: 0.08),
                width: 0.7,
              ),
              bottom: BorderSide(
                color: DnkColors.gold.withValues(alpha: overlapsContent ? 0.36 : 0.14),
                width: 0.85,
              ),
            ),
          ),
          padding: const EdgeInsets.only(top: 6, bottom: 7),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Row 1: Editorial section header + live pill counter + grid/list toggle + glass refresh button
              SizedBox(
                height: 30,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF3E291A), Color(0xFF1E1328)],
                          ),
                          border: Border.all(
                            color: DnkColors.goldBright.withValues(alpha: 0.52),
                            width: 0.85,
                          ),
                        ),
                        child: const Icon(
                          Icons.podcasts_rounded,
                          size: 12.5,
                          color: DnkColors.goldBright,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final maxTitleW = math.max(90.0, c.maxWidth - 96.0);
                            return Row(
                              children: [
                                ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: maxTitleW),
                                  child: const Text(
                                    'Phòng Live đang mở',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                      color: Color(0xFFFFF7E8),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF181126).withValues(alpha: 0.88),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(
                                          color: DnkColors.gold.withValues(alpha: 0.30),
                                          width: 0.75,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (liveCount > 0) ...[
                                            Container(
                                              width: 5,
                                              height: 5,
                                              decoration: const BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: DnkColors.success,
                                              ),
                                            ),
                                            const SizedBox(width: 4.5),
                                          ],
                                          Flexible(
                                            child: Text(
                                              liveCount == 0
                                                  ? 'chưa có phòng'
                                                  : '$liveCount phòng${onlineCount > 0 ? ' · ${_compact(onlineCount)}' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontFamily: 'BeVietnamPro',
                                                fontSize: 10.2,
                                                fontWeight: FontWeight.w700,
                                                color: DnkColors.goldBright,
                                                height: 1.05,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      if (onToggleGrid != null) ...[
                        const SizedBox(width: 6),
                        PressableScale(
                          onTap: onToggleGrid,
                          child: Semantics(
                            button: true,
                            label: isGrid ? 'Xem dạng danh sách' : 'Xem dạng lưới',
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isGrid
                                    ? DnkColors.gold.withValues(alpha: 0.22)
                                    : const Color(0xFF1A1328).withValues(alpha: 0.86),
                                border: Border.all(
                                  color: DnkColors.gold.withValues(alpha: isGrid ? 0.65 : 0.28),
                                  width: 0.8,
                                ),
                              ),
                              child: Icon(
                                isGrid ? Icons.view_agenda_rounded : Icons.grid_view_rounded,
                                size: 14.5,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (onRefresh != null) ...[
                        const SizedBox(width: 6),
                        PressableScale(
                          onTap: onRefresh,
                          child: Semantics(
                            button: true,
                            label: 'Làm mới',
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF1A1328).withValues(alpha: 0.86),
                                border: Border.all(
                                  color: DnkColors.gold.withValues(alpha: 0.28),
                                  width: 0.8,
                                ),
                              ),
                              child: const Icon(
                                Icons.refresh_rounded,
                                size: 15,
                                color: DnkColors.goldBright,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Row 2: Luxury category chips with curated micro-icons
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: LiveCategories.all.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 7),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return _LobbyTopicChip(
                        key: const ValueKey<String>('lobby-topic-pill-all'),
                        label: 'Tất cả',
                        icon: Icons.auto_awesome_rounded,
                        accentColor: DnkColors.goldBright,
                        selected: selectedTopic == null,
                        onTap: () => onTopic(null),
                      );
                    }
                    final cat = LiveCategories.all[index - 1];
                    final visual = LobbyTopicVisuals.of(cat.code);
                    return _LobbyTopicChip(
                      key: ValueKey<String>('lobby-topic-pill-${cat.code}'),
                      label: cat.label,
                      icon: visual.icon,
                      accentColor: visual.chipAccent,
                      selected: selectedTopic == cat.code,
                      onTap: () => onTopic(cat.code),
                    );
                  },
                ),
              ),

              // Row 3: Sculpted velvet-glass segmented sort capsule (zero overflow 360dp-430dp)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF120C1E).withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: DnkColors.gold.withValues(alpha: 0.22),
                      width: 0.85,
                    ),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < sortOptions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 3),
                        Expanded(
                          child: LobbySortPill(
                            label: sortOptions[i].label,
                            icon: _sortIcon(sortOptions[i].code),
                            selected: selectedSort == sortOptions[i].code,
                            onTap: () => onSort(sortOptions[i].code),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant LobbyFilterBarDelegate old) =>
      old.selectedTopic != selectedTopic ||
      old.selectedSort != selectedSort ||
      old.liveCount != liveCount ||
      old.onlineCount != onlineCount ||
      old.isGrid != isGrid;
}

class _LobbyTopicChip extends StatelessWidget {
  const _LobbyTopicChip({
    super.key,
    required this.label,
    required this.icon,
    required this.accentColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      container: true,
      label: label,
      child: PressableScale(
        onTap: onTap,
        scale: 0.96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 11.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFFF2C4),
                      Color(0xFFE2AE4E),
                      Color(0xFFB5732A),
                    ],
                  )
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF211732).withValues(alpha: 0.88),
                      const Color(0xFF150E22).withValues(alpha: 0.90),
                    ],
                  ),
            border: Border.all(
              color: selected
                  ? const Color(0xFFFFF7DE).withValues(alpha: 0.85)
                  : accentColor.withValues(alpha: 0.26),
              width: selected ? 0.95 : 0.8,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 12.5,
                color: selected ? DnkColors.textOnGold : accentColor,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                maxLines: 1,
                style: _kBody.copyWith(
                  fontSize: 11.4,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? DnkColors.textOnGold : const Color(0xFFE5D9EE),
                  height: 1.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LobbySortPill extends StatelessWidget {
  const LobbySortPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      container: true,
      label: label,
      child: PressableScale(
        onTap: onTap,
        scale: 0.97,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10.5),
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF392842), Color(0xFF281B31)],
                  )
                : null,
            border: Border.all(
              color: selected
                  ? DnkColors.goldBright.withValues(alpha: 0.56)
                  : Colors.transparent,
              width: 0.85,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.16),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 12,
                    color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  maxLines: 1,
                  style: _kBody.copyWith(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? const Color(0xFFFFF2D4) : DnkColors.textSecondary,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// Inviting empty state (CustomPainter illustration)
// ======================================================================
class LobbyEmptyState extends StatelessWidget {
  const LobbyEmptyState({
    super.key,
    required this.title,
    required this.message,
    required this.onCreate,
    required this.onSchedule,
    this.createLabel = 'Tạo phòng Live',
    this.scheduleLabel = 'Xem lịch sắp lên sóng',
  });

  final String title;
  final String message;
  final String createLabel;
  final String scheduleLabel;
  final VoidCallback onCreate;
  final VoidCallback onSchedule;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      child: Column(
        children: [
          SizedBox(
            height: 190,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, c) => LobbyAnimatedScene(
                shootingStar: true,
                flyCount: 18,
                archRect: Rect.fromCenter(center: Offset(c.maxWidth / 2 - 18, 104), width: 104, height: 168),
              ),
            ),
          ),
          Text(title,
              textAlign: TextAlign.center,
              style: _kBody.copyWith(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
          const SizedBox(height: 6),
          Text(message,
              textAlign: TextAlign.center,
              style: _kBody.copyWith(fontSize: 12.5, height: 1.45, color: DnkColors.textTertiary)),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              _GoldButton(label: createLabel, icon: Icons.mic_rounded, onTap: onCreate),
              PressableScale(
                onTap: onSchedule,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: DnkColors.gold.withValues(alpha: 0.55)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.event_rounded, size: 14, color: DnkColors.goldBright),
                    const SizedBox(width: 5),
                    Text(scheduleLabel,
                        style: _kBody.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: DnkColors.goldBright)),
                  ]),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Skeleton blocks for the facade while the first load is in flight.
class LobbyFacadeSkeleton extends StatelessWidget {
  const LobbyFacadeSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        children: [
          Container(
            height: LobbyHeroCarousel.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: DnkColors.surface2.withValues(alpha: 0.6),
              border: Border.all(color: DnkColors.borderSoft),
            ),
          ),
        ],
      ),
    );
  }
}

// keep AppTheme import referenced for brand typography consumers
// ignore: unused_element
TextStyle _brand() => AppTheme.brandDisplay(14);
