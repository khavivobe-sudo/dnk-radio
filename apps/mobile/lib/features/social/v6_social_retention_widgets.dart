import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// 14 Vietnamese Voice Profile Traits (Spoon-inspired Voice Identity Tags).
const List<(String code, String label)> kVietnameseVoiceTags14 = [
  ('ngot_ngao', 'Ngọt ngào'),
  ('am_ap', 'Ấm áp'),
  ('de_thuong', 'Dễ thương'),
  ('tram_am', 'Trầm ấm'),
  ('hai_huoc', 'Hài hước'),
  ('quyen_ru', 'Quyến rũ'),
  ('truyen_cam', 'Truyền cảm'),
  ('trong_treo', 'Trong trẻo'),
  ('ca_tinh', 'Cá tính'),
  ('sau_lang', 'Sâu lắng'),
  ('nang_luong', 'Năng lượng'),
  ('bi_an', 'Bí ẩn'),
  ('diu_dang', 'Dịu dàng'),
  ('moc_mac', 'Mộc mạc'),
];

/// Data item for the pinned Following Bar with glowing Live Dot.
class LiveFollowedDjItem {
  const LiveFollowedDjItem({
    required this.roomId,
    required this.userId,
    required this.displayName,
    this.avatarUrl,
    required this.roomTitle,
    this.aiTopicSummary = '',
  });

  final String roomId;
  final String userId;
  final String displayName;
  final String? avatarUrl;
  final String roomTitle;
  final String aiTopicSummary;
}

/// Pinned Following Bar displayed at the top of both Live Lobby and Community Tab.
///
/// Tapping any avatar with the glowing green/crimson Live Dot navigates **directly**
/// into `/live/room` (`onJumpDirectlyToRoom(roomId)`) in one tap — zero intermediate
/// profile screen!
class FollowingLiveDotBar extends StatelessWidget {
  const FollowingLiveDotBar({
    super.key,
    required this.items,
    required this.onJumpDirectlyToRoom,
  });

  final List<LiveFollowedDjItem> items;
  final ValueChanged<String> onJumpDirectlyToRoom;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 88,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final item = items[index];
          return Semantics(
            button: true,
            label: 'Vào thẳng phòng Live của ${item.displayName}',
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onJumpDirectlyToRoom(item.roomId),
              child: SizedBox(
                width: 64,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFFF4D6D),
                              width: 2,
                            ),
                          ),
                          child: CircleAvatar(
                            backgroundColor: const Color(0xFF231C35),
                            child: Text(
                              item.displayName.characters.first.toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            key: ValueKey('live_dot_${item.roomId}'),
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2EE59D),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.black, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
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

/// Khoảnh khắc Thả trôi 24 giờ (Locket-Style Strict Mutual-Follow Moments Card).
class Moment24hItem {
  const Moment24hItem({
    required this.id,
    required this.authorName,
    required this.caption,
    required this.mediaUrl,
    required this.mediaType,
    required this.expiresAtMs,
    this.authorAvatarUrl,
    this.authorId,
    this.createdAtMs,
  });

  final String id;
  final String authorName;
  final String caption;
  final String mediaUrl;
  final String mediaType; // 'webp' | 'image' | 'voice'
  final int expiresAtMs;
  final String? authorAvatarUrl;
  final String? authorId;
  final int? createdAtMs;

  static const int _dayMs = 24 * 60 * 60 * 1000;

  bool isExpired(int nowMs) => expiresAtMs > 0 && expiresAtMs <= nowMs;

  Duration remaining(int nowMs) {
    final diff = expiresAtMs - nowMs;
    return Duration(milliseconds: diff > 0 ? diff : 0);
  }

  double progressRemaining(int nowMs) {
    if (expiresAtMs <= 0) return 1.0;
    final rem = expiresAtMs - nowMs;
    if (rem <= 0) return 0.0;
    return (rem / _dayMs).clamp(0.0, 1.0);
  }

  String remainingLabel(int nowMs) {
    final rem = remaining(nowMs);
    if (rem.inMinutes <= 0) return '< 1p';
    if (rem.inHours <= 0) return '${rem.inMinutes}p';
    final mins = rem.inMinutes % 60;
    return mins > 0 ? '${rem.inHours}h ${mins}p' : '${rem.inHours}h';
  }
}

class Moments24hMutualRail extends StatelessWidget {
  const Moments24hMutualRail({
    super.key,
    required this.moments,
    required this.nowMs,
    this.onCreateTap,
    this.resolveUrl,
  });

  final List<Moment24hItem> moments;
  final int nowMs;
  final VoidCallback? onCreateTap;
  final String Function(String raw)? resolveUrl;

  String _urlOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return resolveUrl != null ? resolveUrl!(trimmed) : trimmed;
  }

  void _openMomentViewer(BuildContext context, Moment24hItem m) {
    final imgUrl = _urlOf(m.mediaUrl);
    final freshNowMs = DateTime.now().millisecondsSinceEpoch;
    final remText = m.remainingLabel(freshNowMs);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng khoảnh khắc 24h',
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440, maxHeight: 680),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Material(
                color: const Color(0xFF151022),
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Live 24h progress bar across top
                    LinearProgressIndicator(
                      value: m.progressRemaining(freshNowMs),
                      minHeight: 3,
                      backgroundColor: Colors.white12,
                      valueColor: const AlwaysStoppedAnimation<Color>(DnkColors.goldBright),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
                      child: Row(
                        children: [
                          _MomentAvatar(
                            name: m.authorName,
                            avatarUrl: m.authorAvatarUrl != null ? _urlOf(m.authorAvatarUrl!) : null,
                            size: 34,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  'Tự tan biến sau $remText',
                                  style: const TextStyle(
                                    fontFamily: 'BeVietnamPro',
                                    fontSize: 11,
                                    color: DnkColors.goldBright,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close_rounded, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: AspectRatio(
                        aspectRatio: 4 / 5,
                        child: m.mediaType == 'voice' || imgUrl.isEmpty
                            ? Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF2B1B46), Color(0xFF130D24)],
                                  ),
                                ),
                                child: const Center(
                                  child: Icon(Icons.graphic_eq_rounded, size: 64, color: DnkColors.goldBright),
                                ),
                              )
                            : CachedNetworkImage(
                                imageUrl: imgUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, _) => const Center(
                                  child: CircularProgressIndicator(strokeWidth: 2, color: DnkColors.gold),
                                ),
                                errorWidget: (_, _, _) => const Center(
                                  child: Icon(Icons.broken_image_rounded, color: Colors.white38, size: 40),
                                ),
                              ),
                      ),
                    ),
                    if (m.caption.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Text(
                          m.caption,
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 14,
                            height: 1.45,
                            color: Colors.white,
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Strictly filter out expired (> 24h) items on every build so stale moments
    // automatically disappear right on time even without a full reload.
    final activeMoments = moments
        .where((m) => !m.isExpired(nowMs))
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFE096), Color(0xFFD49238)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: DnkColors.gold.withValues(alpha: 0.35),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.auto_awesome_motion_rounded,
                  size: 13,
                  color: Color(0xFF1A1206),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thả trôi 24 giờ',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Khoảnh khắc riêng bạn bè Follow 2 chiều · Tự tan sau 24h',
                      style: TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 10.5,
                        color: DnkColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onCreateTap != null)
                GestureDetector(
                  onTap: onCreateTap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFDF8E), Color(0xFFD4963D)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: DnkColors.gold.withValues(alpha: 0.28),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 15, color: Color(0xFF1B1206)),
                        SizedBox(width: 3),
                        Text(
                          'Thả trôi',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1B1206),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 174,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: activeMoments.length + (onCreateTap != null ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              if (onCreateTap != null && index == 0) {
                return _CreateMomentCard(
                  hasMoments: activeMoments.isNotEmpty,
                  onTap: onCreateTap!,
                );
              }
              final m = activeMoments[onCreateTap != null ? index - 1 : index];
              final rem = m.remaining(nowMs);
              final remLabel = m.remainingLabel(nowMs);
              final urgent = rem.inHours < 2;
              final imgUrl = _urlOf(m.mediaUrl);
              final avatarUrl = m.authorAvatarUrl != null ? _urlOf(m.authorAvatarUrl!) : null;

              return GestureDetector(
                onTap: () => _openMomentViewer(context, m),
                child: Container(
                  width: 136,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF281D42), Color(0xFF140E22)],
                    ),
                    border: Border.all(
                      color: (urgent ? const Color(0xFFFF7A90) : DnkColors.gold)
                          .withValues(alpha: 0.45),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.36),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Full-bleed Locket-style photo preview (or acoustic wave gradient)
                      if (m.mediaType != 'voice' && imgUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: imgUrl,
                          fit: BoxFit.cover,
                          memCacheWidth: 360,
                          errorWidget: (_, _, _) => const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF31214F), Color(0xFF150F24)],
                              ),
                            ),
                          ),
                        )
                      else
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF3E265B), Color(0xFF1B122C)],
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.graphic_eq_rounded,
                              size: 40,
                              color: Color(0x88FFE19C),
                            ),
                          ),
                        ),
                      // Cinematic vignette gradient so text & countdown are crisp
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x990A0712),
                              Color(0x140A0712),
                              Color(0xCC090610),
                            ],
                            stops: [0.0, 0.42, 1.0],
                          ),
                        ),
                      ),
                      // Thin glowing 24h remaining progress strip at top
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: LinearProgressIndicator(
                          value: m.progressRemaining(nowMs),
                          minHeight: 2.5,
                          backgroundColor: Colors.white12,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            urgent ? const Color(0xFFFF7A90) : DnkColors.goldBright,
                          ),
                        ),
                      ),
                      // Top row: Author avatar + live countdown pill
                      Positioned(
                        top: 8,
                        left: 8,
                        right: 8,
                        child: Row(
                          children: [
                            _MomentAvatar(
                              name: m.authorName,
                              avatarUrl: avatarUrl,
                              size: 26,
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: (urgent
                                        ? const Color(0xCC7A1C32)
                                        : const Color(0xB8110C1C)),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: (urgent
                                          ? const Color(0xFFFF8BA0)
                                          : DnkColors.goldBright)
                                      .withValues(alpha: 0.55),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.schedule_rounded,
                                    size: 10,
                                    color: urgent
                                        ? const Color(0xFFFFB4C2)
                                        : DnkColors.goldBright,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    remLabel,
                                    style: TextStyle(
                                      fontFamily: 'BeVietnamPro',
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: urgent
                                          ? const Color(0xFFFFDCE3)
                                          : DnkColors.goldBright,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Bottom overlay: Author name + caption
                      Positioned(
                        left: 9,
                        right: 9,
                        bottom: 9,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              m.caption.isEmpty
                                  ? (m.mediaType == 'voice'
                                        ? '🎙️ Tâm sự giọng nói'
                                        : '✨ Khoảnh khắc 24h')
                                  : m.caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 10.5,
                                height: 1.25,
                                color: Color(0xE8F6EEE0),
                                shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CreateMomentCard extends StatelessWidget {
  const _CreateMomentCard({required this.hasMoments, required this.onTap});

  final bool hasMoments;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: hasMoments ? 116 : 210,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2E2046), Color(0xFF1A1329), Color(0xFF281A18)],
          ),
          border: Border.all(
            color: DnkColors.gold.withValues(alpha: 0.45),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: DnkColors.gold.withValues(alpha: 0.12),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFE4A0), Color(0xFFD49238)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: DnkColors.gold.withValues(alpha: 0.42),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: const Icon(Icons.add_a_photo_rounded, size: 22, color: Color(0xFF1A1206)),
            ),
            const SizedBox(height: 10),
            const Text(
              'Gửi khoảnh khắc',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: DnkColors.goldBright,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hasMoments
                  ? 'Tự tan sau 24h'
                  : 'Chia sẻ ảnh đêm nay với bạn thân follow 2 chiều · Tự biến mất sau 24h',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10,
                height: 1.3,
                color: Color(0xB8E8DDF2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MomentAvatar extends StatelessWidget {
  const _MomentAvatar({required this.name, this.avatarUrl, this.size = 26});

  final String name;
  final String? avatarUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final initial = trimmed.isNotEmpty ? trimmed.characters.first.toUpperCase() : '?';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: DnkColors.goldBright, width: 1.3),
        color: const Color(0xFF281F3D),
      ),
      clipBehavior: Clip.antiAlias,
      child: (avatarUrl != null && avatarUrl!.isNotEmpty)
          ? CachedNetworkImage(
              imageUrl: avatarUrl!,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => Center(
                child: Text(
                  initial,
                  style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
                ),
              ),
            )
          : Center(
              child: Text(
                initial,
                style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w700, color: DnkColors.goldBright),
              ),
            ),
    );
  }
}

/// Mandatory Vietnam Decree 147/2024/ND-CP Phone OTP & Guardian Verification Sheet.
class Decree147PhoneOtpSheet extends StatefulWidget {
  const Decree147PhoneOtpSheet({
    super.key,
    required this.onRequestOtp,
    required this.onVerifyOtp,
  });

  final Future<String> Function(String phone, int birthYear, String? guardianPhone)
      onRequestOtp;
  final Future<void> Function(String challengeId, String otpCode) onVerifyOtp;

  @override
  State<Decree147PhoneOtpSheet> createState() => _Decree147PhoneOtpSheetState();
}

class _Decree147PhoneOtpSheetState extends State<Decree147PhoneOtpSheet> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _birthYearCtrl = TextEditingController(text: '2002');
  final TextEditingController _guardianPhoneCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();

  String? _challengeId;
  bool _busy = false;
  String? _error;

  bool get _isUnder16 {
    final yr = int.tryParse(_birthYearCtrl.text.trim());
    if (yr == null) return false;
    return DateTime.now().year - yr < 16;
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _birthYearCtrl.dispose();
    _guardianPhoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Xác thực Số điện thoại Việt Nam (+84)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Theo Nghị định 147/2024/NĐ-CP, tài khoản cần xác thực OTP số điện thoại di động trước khi mở mic Livestream, bình luận hoặc đăng bài.',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            if (_challengeId == null) ...[
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Số điện thoại di động (+84 / 09x)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _birthYearCtrl,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Năm sinh'),
              ),
              if (_isUnder16) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _guardianPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'SĐT Cha mẹ / Người giám hộ (dành cho dưới 16 tuổi)',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() {
                          _busy = true;
                          _error = null;
                        });
                        try {
                          final yr = int.tryParse(_birthYearCtrl.text.trim()) ?? 2000;
                          final cid = await widget.onRequestOtp(
                            _phoneCtrl.text.trim(),
                            yr,
                            _isUnder16 ? _guardianPhoneCtrl.text.trim() : null,
                          );
                          if (mounted) setState(() => _challengeId = cid);
                        } catch (e) {
                          if (mounted) setState(() => _error = '$e');
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                child: const Text('Nhận mã OTP'),
              ),
            ] else ...[
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Nhập mã OTP 6 chữ số'),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final nav = Navigator.of(context);
                        setState(() {
                          _busy = true;
                          _error = null;
                        });
                        try {
                          await widget.onVerifyOtp(
                            _challengeId!,
                            _otpCtrl.text.trim(),
                          );
                          if (mounted) nav.pop(true);
                        } catch (e) {
                          if (mounted) setState(() => _error = '$e');
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                child: const Text('Xác nhận OTP & Mở khoá Tương tác'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: Colors.redAccent),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Voice Profile 14 Vietnamese Tags interactive chip wall.
class VoiceProfileTagsWrap extends StatelessWidget {
  const VoiceProfileTagsWrap({
    super.key,
    required this.tallies,
    this.onVote,
  });

  final Map<String, int> tallies;
  final ValueChanged<String>? onVote;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tag in kVietnameseVoiceTags14)
          ActionChip(
            label: Text(
              '${tag.$2}${tallies[tag.$1] != null ? ' (${tallies[tag.$1]})' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            onPressed: onVote == null ? null : () => onVote!(tag.$1),
          ),
      ],
    );
  }
}
