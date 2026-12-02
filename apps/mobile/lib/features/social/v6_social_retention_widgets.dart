import 'package:flutter/material.dart';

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
  });

  final String id;
  final String authorName;
  final String caption;
  final String mediaUrl;
  final String mediaType; // 'webp' | 'voice'
  final int expiresAtMs;

  Duration remaining(int nowMs) {
    final diff = expiresAtMs - nowMs;
    return Duration(milliseconds: diff > 0 ? diff : 0);
  }
}

class Moments24hMutualRail extends StatelessWidget {
  const Moments24hMutualRail({
    super.key,
    required this.moments,
    required this.nowMs,
    this.onCreateTap,
  });

  final List<Moment24hItem> moments;
  final int nowMs;
  final VoidCallback? onCreateTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_motion_rounded, size: 17),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Thả trôi 24 giờ · Chỉ bạn bè Follow 2 chiều',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              if (onCreateTap != null)
                TextButton.icon(
                  onPressed: onCreateTap,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                  label: const Text('Thả trôi'),
                ),
            ],
          ),
        ),
        if (moments.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Chưa có khoảnh khắc mới từ bạn bè follow chéo trong 24h qua.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          )
        else
          SizedBox(
            height: 112,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: moments.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final m = moments[index];
                final hrs = m.remaining(nowMs).inHours;
                return Container(
                  width: 150,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: const Color(0xFF1B152B),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '${hrs}h',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Colors.amber,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        m.caption.isEmpty
                            ? (m.mediaType == 'voice'
                                  ? '🎙️ Tâm sự giọng nói'
                                  : '📷 Ảnh khoảnh khắc')
                            : m.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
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
