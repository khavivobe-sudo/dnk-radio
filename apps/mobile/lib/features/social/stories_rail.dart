import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import '../common/ui.dart';
import 'ig_api.dart';
import 'ig_events.dart';
import 'ig_models.dart';
import 'story_viewer.dart';

/// The 24h stories rail at the very top of “Dòng trôi”.
///
/// Your own bubble comes first (ring + “+” to publish from camera roll); each
/// follower's bubble opens the fullscreen [StoryViewer]. Data comes from
/// `GET /stories/feed`, publish from `POST /stories` after a `/media` upload.
class StoriesRail extends StatefulWidget {
  const StoriesRail({super.key});

  @override
  State<StoriesRail> createState() => _StoriesRailState();
}

class _StoriesRailState extends State<StoriesRail> {
  bool _loading = true;
  Object? _error;
  List<IgStoryGroup> _groups = const [];
  int _seenRevision = 0;
  bool _publishing = false;

  String? get _myId => context.read<AuthState>().user?.id;

  @override
  void initState() {
    super.initState();
    IgEvents.instance.addListener(_onEvents);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    IgEvents.instance.removeListener(_onEvents);
    super.dispose();
  }

  void _onEvents() {
    if (!mounted) return;
    if (IgEvents.instance.storiesRevision != _seenRevision) {
      _seenRevision = IgEvents.instance.storiesRevision;
      _load(silent: true);
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final groups = await IgApi(context.api).storiesFeed();
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  IgStoryGroup? get _ownGroup {
    final id = _myId;
    if (id == null) return null;
    for (final group in _groups) {
      if (group.author.id == id) return group;
    }
    return null;
  }

  List<IgStoryGroup> get _viewerGroups {
    final ordered = [..._groups];
    ordered.sort((a, b) {
      if (a.author.id == _myId) return -1;
      if (b.author.id == _myId) return 1;
      final aSeen = a.allViewed ? 1 : 0;
      final bSeen = b.allViewed ? 1 : 0;
      return aSeen.compareTo(bSeen);
    });
    return ordered;
  }

  Future<void> _openGroup(IgStoryGroup group) async {
    Haptics.tap();
    final groups = _viewerGroups;
    final index = groups.indexWhere(
      (item) => item.author.id == group.author.id,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => StoryViewer(
          groups: groups,
          initialGroupIndex: index < 0 ? 0 : index,
          onViewed: (storyId) {
            if (!mounted) return;
            setState(() {
              for (final item in _groups) {
                for (final story in item.stories) {
                  if (story.id == storyId) story.viewedByMe = true;
                }
              }
            });
          },
        ),
      ),
    );
    if (mounted) _seenRevision = IgEvents.instance.storiesRevision;
  }

  Future<void> _compose() async {
    if (_publishing) return;
    Haptics.tap();
    final media = await pickAndUploadImage(context, purpose: 'post');
    if (media == null || !mounted) return;
    final draft = await DnkBottomSheet.show<_StoryDraft>(
      context,
      child: _StoryComposeSheet(mediaUrl: media.url),
    );
    if (draft == null || !mounted) return;
    setState(() => _publishing = true);
    try {
      final story = await IgApi(context.api).createStory(
        mediaUrl: media.url,
        caption: draft.caption,
        closeFriendsOnly: draft.closeFriendsOnly,
      );
      if (!mounted) return;
      if (story != null) {
        IgEvents.instance.storyPublished();
        _seenRevision = IgEvents.instance.storiesRevision;
      }
      Haptics.impact();
      showSnack(context, 'Đã đăng tin 24 giờ');
      await _load(silent: true);
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    } catch (_) {
      if (!mounted) return;
      showSnack(
        context,
        'Không đăng được tin. Vui lòng thử lại.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null && _groups.isEmpty && !_loading) {
      return _railSkeleton(showRetry: true);
    }
    if (_loading && _groups.isEmpty) return _railSkeleton();
    final own = _ownGroup;
    final others = _groups
        .where((group) => group.author.id != _myId)
        .toList(growable: false);
    return SizedBox(
      height: 118,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        physics: const BouncingScrollPhysics(),
        children: [
          _bubble(
            name: 'Tin của bạn',
            avatarUrl: context.read<AuthState>().user?.avatarUrl,
            initials: context.read<AuthState>().user?.initials ?? 'B',
            own: true,
            viewed: own == null ? true : own.allViewed,
            hasStory: own != null,
            busy: _publishing,
            onTap: () {
              if (own != null) {
                _openGroup(own);
              } else {
                _compose();
              }
            },
            onPlusTap: _compose,
          ),
          for (final group in others)
            _bubble(
              name: group.author.displayName,
              avatarUrl: group.author.avatarUrl,
              initials: group.author.initials,
              viewed: group.allViewed,
              hasStory: true,
              onTap: () => _openGroup(group),
            ),
        ],
      ),
    );
  }

  Widget _bubble({
    required String name,
    required String? avatarUrl,
    required String initials,
    bool own = false,
    bool viewed = false,
    bool hasStory = false,
    bool busy = false,
    required VoidCallback onTap,
    VoidCallback? onPlusTap,
  }) {
    final ringColors = viewed
        ? const [Color(0x33FFFFFF), Color(0x22FFFFFF)]
        : const [Color(0xFFFFE7B0), DnkColors.gold, DnkColors.copper];
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: FadeSlideIn(
        offset: 0.06,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 70,
            child: Column(
              children: [
                SizedBox(
                  width: 66,
                  height: 66,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: ringColors,
                          ),
                          boxShadow: viewed
                              ? null
                              : [
                                  BoxShadow(
                                    color: DnkColors.gold.withValues(
                                      alpha: 0.35,
                                    ),
                                    blurRadius: 12,
                                  ),
                                ],
                        ),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.all(2.5),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: StreamPaletteNight.ink,
                            ),
                            child: DnkAvatar(
                              imageUrl: context.api.absoluteUrl(avatarUrl),
                              initials: initials,
                              size: 55,
                              borderColor: DnkColors.gold.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (own)
                        Positioned(
                          right: -2,
                          bottom: 0,
                          child: GestureDetector(
                            onTap: busy ? null : onPlusTap,
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: DnkColors.goldGradient,
                                border: Border.all(
                                  color: StreamPaletteNight.ink,
                                  width: 2,
                                ),
                              ),
                              child: busy
                                  ? const Padding(
                                      padding: EdgeInsets.all(5),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.6,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                              DnkColors.textOnGold,
                                            ),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.add_rounded,
                                      size: 14,
                                      color: DnkColors.textOnGold,
                                    ),
                            ),
                          ),
                        ),
                      if (own && !hasStory)
                        const Positioned(left: -2, top: -2, child: _NewDot()),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10,
                    fontWeight: viewed ? FontWeight.w400 : FontWeight.w600,
                    color: viewed
                        ? DnkColors.textTertiary
                        : DnkColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _railSkeleton({bool showRetry = false}) {
    return SizedBox(
      height: 118,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: GestureDetector(
                onTap: showRetry ? () => _load() : null,
                child: Column(
                  children: [
                    Container(
                      width: 66,
                      height: 66,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: DnkColors.surface2,
                        border: Border.all(color: DnkColors.borderSoft),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      width: 42,
                      height: 7,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: DnkColors.surface2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tiny gold “new story” marker for your own empty bubble.
class _NewDot extends StatelessWidget {
  const _NewDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 13,
      height: 13,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: DnkColors.goldBright,
        border: Border.all(color: StreamPaletteNight.ink, width: 2),
        boxShadow: [
          BoxShadow(
            color: DnkColors.gold.withValues(alpha: 0.55),
            blurRadius: 8,
          ),
        ],
      ),
    );
  }
}

class _StoryDraft {
  const _StoryDraft({required this.caption, required this.closeFriendsOnly});

  final String caption;
  final bool closeFriendsOnly;
}

class _StoryComposeSheet extends StatefulWidget {
  const _StoryComposeSheet({required this.mediaUrl});

  final String mediaUrl;

  @override
  State<_StoryComposeSheet> createState() => _StoryComposeSheetState();
}

class _StoryComposeSheetState extends State<_StoryComposeSheet> {
  final TextEditingController _caption = TextEditingController();
  bool _closeFriends = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Tin mới',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  color: DnkColors.gold.withValues(alpha: 0.16),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.4),
                  ),
                ),
                child: const Text(
                  '24 GIỜ',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(DnkRadius.lg),
            child: SizedBox(
              height: 210,
              child: RemoteImage(
                url: widget.mediaUrl,
                fallbackIcon: Icons.auto_awesome_rounded,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _caption,
            maxLength: 300,
            maxLines: 3,
            minLines: 1,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 14,
              color: DnkColors.textPrimary,
            ),
            cursorColor: DnkColors.gold,
            decoration: InputDecoration(
              hintText: 'Viết một dòng cho tin này…',
              hintStyle: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13,
                color: DnkColors.textTertiary,
              ),
              counterText: '',
              filled: true,
              fillColor: DnkColors.surface2,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DnkRadius.md),
                borderSide: const BorderSide(color: DnkColors.borderSoft),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DnkRadius.md),
                borderSide: const BorderSide(color: DnkColors.borderSoft),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(DnkRadius.md),
                borderSide: const BorderSide(color: DnkColors.gold, width: 1.2),
              ),
            ),
          ),
          SwitchListTile(
            value: _closeFriends,
            onChanged: (value) => setState(() => _closeFriends = value),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: DnkColors.gold,
            title: const Text(
              'Chỉ bạn thân',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 13.5,
                color: DnkColors.textPrimary,
              ),
            ),
            subtitle: const Text(
              'Chỉ những người bạn chọn mới thấy tin này.',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 11,
                color: DnkColors.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          PrimaryButton(
            label: 'Đăng tin',
            icon: Icons.auto_awesome_rounded,
            onPressed: () {
              Haptics.tap();
              Navigator.of(context).pop(
                _StoryDraft(
                  caption: _caption.text.trim(),
                  closeFriendsOnly: _closeFriends,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Dark ink used behind story rings (kept local to avoid a chat import).
abstract final class StreamPaletteNight {
  static const Color ink = Color(0xFF14101C);
}
