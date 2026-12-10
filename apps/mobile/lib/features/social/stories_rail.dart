import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/common.dart';
import '../common/motion.dart';
import 'decree147_gate.dart';
import 'ig_api.dart';
import 'ig_events.dart';
import 'ig_models.dart';
import 'story_viewer.dart';

/// The 24h stories rail at the very top of Cộng đồng / Dòng trôi.
///
/// Your own bubble comes first (ring + “+” to publish a photo or Text Story);
/// each follower's bubble opens the fullscreen [StoryViewer]. Media is NEVER
/// uploaded until the user explicitly confirms "Đăng tin" in the compose sheet.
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
  Timer? _expiryTimer;

  String? get _myId => context.read<AuthState>().user?.id;

  @override
  void initState() {
    super.initState();
    IgEvents.instance.addListener(_onEvents);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    // Actively evict expired 24h stories every 30s so items vanish right at 24h.
    _expiryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _evictExpiredStories());
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    IgEvents.instance.removeListener(_onEvents);
    super.dispose();
  }

  List<IgStoryGroup> _filterActiveGroups(List<IgStoryGroup> source) {
    final now = DateTime.now();
    final out = <IgStoryGroup>[];
    for (final group in source) {
      final active = group.stories.where((s) {
        final expiry =
            s.expiresAt ?? s.createdAt?.add(const Duration(hours: 24));
        return expiry == null || expiry.isAfter(now);
      }).toList(growable: false);
      if (active.isNotEmpty) {
        out.add(IgStoryGroup(author: group.author, stories: active));
      }
    }
    return out;
  }

  void _evictExpiredStories() {
    if (!mounted || _groups.isEmpty) return;
    final filtered = _filterActiveGroups(_groups);
    final beforeCount = _groups.fold<int>(0, (sum, g) => sum + g.stories.length);
    final afterCount = filtered.fold<int>(0, (sum, g) => sum + g.stories.length);
    if (afterCount != beforeCount) {
      setState(() => _groups = filtered);
    }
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
      final groups = _filterActiveGroups(await IgApi(context.api).storiesFeed());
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
          onDeleted: (_) {
            if (mounted) unawaited(_load(silent: true));
          },
        ),
      ),
    );
    if (mounted) _seenRevision = IgEvents.instance.storiesRevision;
  }

  /// Uploads story bytes using `purpose: 'story'`, gracefully falling back to
  /// `'post'` if an older backend rejects the `'story'` enum value.
  Future<String> _uploadStoryMedia(Uint8List bytes, String mimeType) async {
    final api = context.api;
    try {
      final uploaded = await api.uploadImage(
        bytes: bytes,
        mimeType: mimeType,
        purpose: 'story',
      );
      return uploaded.url;
    } on ApiException catch (e) {
      if (e.statusCode == 400) {
        final fallback = await api.uploadImage(
          bytes: bytes,
          mimeType: mimeType,
          purpose: 'post',
        );
        return fallback.url;
      }
      rethrow;
    }
  }

  Future<void> _compose() async {
    if (_publishing) return;
    Haptics.tap();
    // Open the compose sheet FIRST with local-only preview; only upload after
    // the user taps "Đăng tin" so cancelling never leaves orphaned files.
    final draft = await DnkBottomSheet.show<_StoryDraft>(
      context,
      child: const _StoryComposeSheet(),
    );
    if (draft == null || !mounted) return;
    setState(() => _publishing = true);
    try {
      final mediaUrl = await _uploadStoryMedia(draft.bytes, draft.mimeType);
      if (!mounted) return;
      final story = await IgApi(context.api).createStory(
        mediaUrl: mediaUrl,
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
      if (await handleDecree147Error(context, error)) return;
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
    final activeStoryCount = _groups.fold<int>(
      0,
      (sum, g) => sum + g.stories.length,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
          child: Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: DnkColors.goldBright,
              ),
              const SizedBox(width: 6),
              const Text(
                'Tin 24 giờ',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: DnkColors.textPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: DnkColors.gold.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  activeStoryCount > 0
                      ? '$activeStoryCount tin · tự tan sau 24h'
                      : 'Tự tan sau 24h',
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: DnkColors.goldBright,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 112,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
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
        ),
      ],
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
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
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
  const _StoryDraft({
    required this.bytes,
    required this.mimeType,
    required this.caption,
    required this.closeFriendsOnly,
  });

  final Uint8List bytes;
  final String mimeType;
  final String caption;
  final bool closeFriendsOnly;
}

enum _StoryMode { photo, text }

class _StoryGradientPreset {
  const _StoryGradientPreset(this.name, this.colors);

  final String name;
  final List<Color> colors;
}

const List<_StoryGradientPreset> _kTextStoryGradients = [
  _StoryGradientPreset('Hoàng hôn', [Color(0xFF4A1D42), Color(0xFFD47B38)]),
  _StoryGradientPreset('Đêm radio', [Color(0xFF141026), Color(0xFF3E295E)]),
  _StoryGradientPreset('Ngọc lục', [Color(0xFF0F3B3A), Color(0xFF2E8B7A)]),
  _StoryGradientPreset('Hồng sen', [Color(0xFF5A1846), Color(0xFFCC4B7A)]),
  _StoryGradientPreset('Ánh vàng', [Color(0xFF3A2811), Color(0xFFC4923B)]),
];

class _StoryComposeSheet extends StatefulWidget {
  const _StoryComposeSheet();

  @override
  State<_StoryComposeSheet> createState() => _StoryComposeSheetState();
}

class _StoryComposeSheetState extends State<_StoryComposeSheet> {
  final TextEditingController _caption = TextEditingController();
  final TextEditingController _storyText = TextEditingController();
  final GlobalKey _textCanvasKey = GlobalKey();

  _StoryMode _mode = _StoryMode.photo;
  Uint8List? _photoBytes;
  String _photoMime = 'image/jpeg';
  int _gradientIndex = 0;
  bool _closeFriends = false;
  bool _rendering = false;

  @override
  void dispose() {
    _caption.dispose();
    _storyText.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    Haptics.tap();
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(
        source: kIsWeb ? ImageSource.gallery : source,
        maxWidth: 1600,
        imageQuality: 88,
        requestFullMetadata: false,
      );
      if (file == null) return;
      final rawBytes = Uint8List.fromList(await file.readAsBytes());
      final normalized = await normalizePickedImageBytes(
        rawBytes,
        name: file.name,
        hintedMime: file.mimeType,
        maxDimension: 1600,
      );
      if (!mounted) return;
      setState(() {
        _photoBytes = normalized.bytes;
        _photoMime = normalized.mimeType;
      });
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        'Không chọn được ảnh: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    }
  }

  /// Captures the [RepaintBoundary] text story card into PNG bytes, with a
  /// pure-Canvas fallback if [RenderRepaintBoundary.toImage] fails.
  Future<Uint8List> _renderTextStoryPng() async {
    try {
      final boundary =
          _textCanvasKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 2.0);
        try {
          final byteData = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (byteData != null) {
            return byteData.buffer.asUint8List();
          }
        } finally {
          image.dispose();
        }
      }
    } catch (_) {
      // Fall through to the direct PictureRecorder fallback below.
    }
    return _fallbackRenderTextStoryPng(
      _storyText.text.trim(),
      _kTextStoryGradients[_gradientIndex].colors,
    );
  }

  Future<Uint8List> _fallbackRenderTextStoryPng(
    String text,
    List<Color> colors,
  ) async {
    const width = 720.0;
    const height = 1280.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(width, height),
        colors,
      );
    canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), paint);
    final paragraphBuilder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: TextAlign.center,
        fontSize: 44,
        fontWeight: FontWeight.w700,
        height: 1.4,
      ),
    )
      ..pushStyle(ui.TextStyle(color: Colors.white))
      ..addText(text);
    final paragraph = paragraphBuilder.build()
      ..layout(const ui.ParagraphConstraints(width: width - 96));
    canvas.drawParagraph(
      paragraph,
      Offset(48, (height - paragraph.height) / 2),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width.toInt(), height.toInt());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  Future<void> _submit() async {
    if (_rendering) return;
    Haptics.tap();
    if (_mode == _StoryMode.photo) {
      final bytes = _photoBytes;
      if (bytes == null) {
        showSnack(context, 'Hãy chọn một ảnh trước khi đăng tin.', isError: true);
        return;
      }
      Navigator.of(context).pop(
        _StoryDraft(
          bytes: bytes,
          mimeType: _photoMime,
          caption: _caption.text.trim(),
          closeFriendsOnly: _closeFriends,
        ),
      );
      return;
    }

    final text = _storyText.text.trim();
    if (text.isEmpty) {
      showSnack(context, 'Hãy nhập nội dung cho tin văn bản.', isError: true);
      return;
    }
    setState(() => _rendering = true);
    try {
      final png = await _renderTextStoryPng();
      if (!mounted) return;
      Navigator.of(context).pop(
        _StoryDraft(
          bytes: png,
          mimeType: 'image/png',
          caption: _caption.text.trim().isNotEmpty ? _caption.text.trim() : text,
          closeFriendsOnly: _closeFriends,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _rendering = false);
      showSnack(
        context,
        'Không tạo được ảnh tin văn bản: ${ApiException.friendlyMessage(e)}',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final preset = _kTextStoryGradients[_gradientIndex];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 18 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Tạo tin mới',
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
          // Mode switcher: Photo vs Text Story
          Row(
            children: [
              Expanded(
                child: _ModeTab(
                  icon: Icons.photo_outlined,
                  label: 'Tin ảnh',
                  selected: _mode == _StoryMode.photo,
                  onTap: () => setState(() => _mode = _StoryMode.photo),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ModeTab(
                  icon: Icons.text_fields_rounded,
                  label: 'Tin văn bản',
                  selected: _mode == _StoryMode.text,
                  onTap: () => setState(() => _mode = _StoryMode.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_mode == _StoryMode.photo) ...[
            if (_photoBytes != null)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(DnkRadius.lg),
                    child: SizedBox(
                      height: 220,
                      width: double.infinity,
                      child: Image.memory(_photoBytes!, fit: BoxFit.cover),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: GestureDetector(
                      onTap: () => _pickPhoto(ImageSource.gallery),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'Đổi ảnh',
                          style: TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else
              Container(
                height: 180,
                decoration: BoxDecoration(
                  color: DnkColors.surface2,
                  borderRadius: BorderRadius.circular(DnkRadius.lg),
                  border: Border.all(color: DnkColors.borderSoft),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _PickSourceButton(
                      icon: Icons.photo_library_outlined,
                      label: 'Thư viện ảnh',
                      onTap: () => _pickPhoto(ImageSource.gallery),
                    ),
                    if (!kIsWeb) ...[
                      const SizedBox(width: 24),
                      _PickSourceButton(
                        icon: Icons.camera_alt_outlined,
                        label: 'Chụp ảnh',
                        onTap: () => _pickPhoto(ImageSource.camera),
                      ),
                    ],
                  ],
                ),
              ),
          ] else ...[
            // Text Story preview rendered inside RepaintBoundary for PNG export
            RepaintBoundary(
              key: _textCanvasKey,
              child: Container(
                height: 230,
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DnkRadius.lg),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: preset.colors,
                  ),
                ),
                alignment: Alignment.center,
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _storyText,
                  builder: (_, val, _) => Text(
                    val.text.trim().isEmpty
                        ? 'Nhập dòng tâm sự cho tin văn bản…'
                        : val.text.trim(),
                    textAlign: TextAlign.center,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                      color: val.text.trim().isEmpty
                          ? Colors.white.withValues(alpha: 0.55)
                          : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Gradient palette picker
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _kTextStoryGradients.length; i++)
                  GestureDetector(
                    onTap: () {
                      Haptics.tap();
                      setState(() => _gradientIndex = i);
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: _kTextStoryGradients[i].colors,
                        ),
                        border: Border.all(
                          color: _gradientIndex == i
                              ? DnkColors.goldBright
                              : Colors.white24,
                          width: _gradientIndex == i ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _storyText,
              maxLength: 220,
              maxLines: 3,
              minLines: 1,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 14,
                color: DnkColors.textPrimary,
              ),
              cursorColor: DnkColors.gold,
              decoration: InputDecoration(
                hintText: 'Viết nội dung hiện trên nền tin…',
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
                  borderSide: const BorderSide(
                    color: DnkColors.gold,
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ],
          if (_mode == _StoryMode.photo) ...[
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
                hintText: 'Viết một dòng cho tin này (tuỳ chọn)…',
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
                  borderSide: const BorderSide(
                    color: DnkColors.gold,
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ],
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
            loading: _rendering,
            onPressed: _rendering ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? DnkColors.gold.withValues(alpha: 0.16)
              : DnkColors.surface2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? DnkColors.gold : DnkColors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? DnkColors.goldBright : DnkColors.textTertiary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? DnkColors.goldBright
                    : DnkColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickSourceButton extends StatelessWidget {
  const _PickSourceButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DnkColors.gold.withValues(alpha: 0.14),
              border: Border.all(color: DnkColors.gold.withValues(alpha: 0.45)),
            ),
            child: Icon(icon, size: 25, color: DnkColors.goldBright),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: DnkColors.textSecondary,
            ),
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
