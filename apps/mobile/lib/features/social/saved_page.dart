import 'package:flutter/material.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/day_phase.dart';
import '../../core/widgets/common.dart';
import '../common/ui.dart';
import 'ig_api.dart';
import 'ig_grid.dart';
import 'ig_models.dart';

/// "Đã lưu" — named shelves of saved posts (v3.6).
///
/// Two levels, in one page:
///
///  1. **Shelf list** (default): every collection as a 2×2 cover mosaic with its
///     item count. Tapping a shelf opens its grid; long-pressing offers rename
///     and delete; the trailing "＋" creates one.
///  2. **Shelf contents**: the reuses [`IgPostGrid`] so paging, empty states and
///     the post menu behave exactly like Explore and the hashtag page.
///
/// The flat "everything I saved" list still lives at
/// [`IgCollectionPage`] (`IgCollectionMode.saved`); this page is the *filing*
/// view on top of it, so both entry points stay useful.
class SavedPage extends StatefulWidget {
  const SavedPage({super.key});

  @override
  State<SavedPage> createState() => _SavedPageState();
}

class _SavedPageState extends State<SavedPage> {
  List<SavedCollection> _collections = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final collections = await IgApi(context.api).savedCollections();
      if (!mounted) return;
      setState(() {
        _collections = collections;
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

  Future<void> _create() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NameDialog(title: 'Bộ sưu tập mới'),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final created = await IgApi(context.api).createCollection(name.trim());
      if (!mounted) return;
      if (created != null) {
        setState(() => _collections = [created, ..._collections]);
      } else {
        await _load(silent: true);
      }
      Haptics.impact();
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> _rename(SavedCollection collection) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Đổi tên bộ sưu tập',
        initial: collection.name,
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final updated = await IgApi(
        context.api,
      ).renameCollection(collection.id, name.trim());
      if (!mounted) return;
      setState(() {
        _collections = [
          for (final item in _collections)
            if (item.id == collection.id) updated ?? item else item,
        ];
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  Future<void> _delete(SavedCollection collection) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: DnkColors.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        title: const Text(
          'Xoá bộ sưu tập?',
          style: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        content: Text(
          '“${collection.name}” sẽ bị xoá khỏi danh sách. '
          'Những bài viết bên trong vẫn còn trong mục Đã lưu.',
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 12.5,
            height: 1.55,
            color: DnkColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Huỷ'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              'Xoá',
              style: TextStyle(color: DnkColors.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await IgApi(context.api).deleteCollection(collection.id);
      if (!mounted) return;
      setState(() {
        _collections = [
          for (final item in _collections)
            if (item.id != collection.id) item,
        ];
      });
      Haptics.tap();
    } on ApiException catch (error) {
      if (!mounted) return;
      showSnack(context, error.friendly, isError: true);
    }
  }

  void _open(SavedCollection collection) {
    Haptics.tap();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _CollectionPage(collection: collection),
      ),
    );
  }

  Future<void> _showActions(SavedCollection collection) async {
    Haptics.tap();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: DnkColors.surface2,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: DnkColors.borderSoft),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: DnkColors.textSecondary,
                ),
                title: const Text(
                  'Đổi tên',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    color: DnkColors.textPrimary,
                  ),
                ),
                onTap: () => Navigator.of(sheetContext).pop('rename'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: DnkColors.danger,
                ),
                title: const Text(
                  'Xoá bộ sưu tập',
                  style: TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 13,
                    color: DnkColors.danger,
                  ),
                ),
                onTap: () => Navigator.of(sheetContext).pop('delete'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') {
      await _rename(collection);
    } else if (action == 'delete') {
      await _delete(collection);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: const [
            Icon(
              Icons.collections_bookmark_outlined,
              size: 18,
              color: DnkColors.goldBright,
            ),
            SizedBox(width: 8),
            Text(
              'Bộ sưu tập',
              style: TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: DnkColors.textPrimary,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _create,
            icon: const Icon(
              Icons.add_rounded,
              size: 22,
              color: DnkColors.goldBright,
            ),
            tooltip: 'Bộ sưu tập mới',
          ),
        ],
      ),
      body: RefreshIndicator(
        color: DnkColors.gold,
        backgroundColor: DnkColors.surface2,
        onRefresh: () => _load(silent: true),
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading && _collections.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: const [
          ShimmerBox(height: 132, radius: 18),
          SizedBox(height: 12),
          ShimmerBox(height: 132, radius: 18),
        ],
      );
    }
    if (_error != null && _collections.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 40),
        children: [
          ErrorView(
            error: _error!,
            onRetry: () => _load(),
          ),
        ],
      );
    }
    if (_collections.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(30, 60, 30, 40),
        children: [
          Center(
            child: Icon(
              Icons.collections_bookmark_outlined,
              size: 42,
              color: DnkColors.gold.withValues(alpha: 0.4),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Chưa có bộ sưu tập nào',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: DnkColors.textPrimary,
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'Gom những tờ giấy bạn muốn giữ riêng thành từng ngăn: '
            'công thức, nhạc hay, câu nói tâm đắc…',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'BeVietnamPro',
              fontSize: 11.5,
              height: 1.6,
              color: DnkColors.textTertiary,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              width: 190,
              child: PrimaryButton(
                label: 'Tạo bộ sưu tập',
                icon: Icons.add_rounded,
                height: 42,
                onPressed: _create,
              ),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      itemCount: _collections.length + 1,
      itemBuilder: (context, index) {
        if (index == _collections.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              '${_collections.length} bộ sưu tập · chỉ mình bạn thấy',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'BeVietnamPro',
                fontSize: 10,
                color: DnkColors.textTertiary,
              ),
            ),
          );
        }
        final collection = _collections[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ShelfCard(
            collection: collection,
            onTap: () => _open(collection),
            onLongPress: () => _showActions(collection),
          ),
        );
      },
    );
  }
}

// ===========================================================================
// SHELF CARD — 2×2 cover mosaic + name + count
// ===========================================================================
class _ShelfCard extends StatelessWidget {
  const _ShelfCard({
    required this.collection,
    required this.onTap,
    required this.onLongPress,
  });

  final SavedCollection collection;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 138,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: DnkColors.surface2.withValues(alpha: 0.6),
          border: Border.all(color: DnkColors.borderSoft),
        ),
        child: Row(
          children: [
            _CoverMosaic(urls: collection.coverUrls, itemCount: collection.itemCount),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      collection.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'BeVietnamPro',
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: DnkColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        const Icon(
                          Icons.photo_library_outlined,
                          size: 12,
                          color: DnkColors.textTertiary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${collection.itemCount} tờ giấy',
                          style: const TextStyle(
                            fontFamily: 'BeVietnamPro',
                            fontSize: 10.5,
                            color: DnkColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 15,
                        color: DnkColors.gold.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Left half of a shelf: up to four covers in a 2×2 mosaic, or one big cover.
class _CoverMosaic extends StatelessWidget {
  const _CoverMosaic({required this.urls, required this.itemCount});

  final List<String> urls;
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final radius = const BorderRadius.horizontal(left: Radius.circular(17));
    if (urls.isEmpty) {
      return ClipRRect(
        borderRadius: radius,
        child: Container(
          width: 124,
          height: double.infinity,
          color: DnkColors.surface3,
          alignment: Alignment.center,
          child: Icon(
            Icons.auto_awesome_outlined,
            size: 26,
            color: DnkColors.gold.withValues(alpha: 0.45),
          ),
        ),
      );
    }
    final shown = urls.take(4).toList();
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: 124,
        height: double.infinity,
        child: shown.length == 1
            ? RemoteImage(url: shown.first, fit: BoxFit.cover)
            : GridView.count(
                crossAxisCount: 2,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final url in shown) RemoteImage(url: url),
                  // Pad a 2/3-image mosaic so the grid always fills its box.
                  for (var i = shown.length; i < 4; i++)
                    const ColoredBox(color: DnkColors.surface3),
                ],
              ),
      ),
    );
  }
}

// ===========================================================================
// ONE SHELF — its posts
// ===========================================================================
class _CollectionPage extends StatefulWidget {
  const _CollectionPage({required this.collection});

  final SavedCollection collection;

  @override
  State<_CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<_CollectionPage> {
  late SavedCollection _collection = widget.collection;

  @override
  Widget build(BuildContext context) {
    final palette = DayPhaseScope.paletteOf(context);
    final api = context.api;
    return Scaffold(
      backgroundColor: palette.ink,
      appBar: AppBar(
        backgroundColor: palette.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _collection.name,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: DnkColors.textPrimary,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                '${_collection.itemCount} tờ',
                style: const TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ),
          ),
        ],
      ),
      body: IgPostGrid(
        key: ValueKey<String>('shelf-${_collection.id}'),
        fetch: (cursor) async {
          final page = await IgApi(
            api,
          ).collectionItems(_collection.id, cursor: cursor);
          final collection = page.collection;
          if (collection != null && collection.itemCount != _collection.itemCount) {
            // Keep the header count honest as the reader scrolls/removes posts.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _collection = collection);
            });
          }
          return (items: page.items, nextCursor: page.nextCursor);
        },
        header: Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
          child: Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 12,
                color: DnkColors.textTertiary,
              ),
              const SizedBox(width: 5),
              const Text(
                'Chỉ mình bạn thấy ngăn này',
                style: TextStyle(
                  fontFamily: 'BeVietnamPro',
                  fontSize: 10.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
        emptyTitle: 'Ngăn này còn trống',
        emptyMessage:
            'Mở một bài viết, chọn “Lưu vào bộ sưu tập” rồi chọn ngăn này.',
      ),
    );
  }
}

// ===========================================================================
// NAME DIALOG — shared by create + rename
// ===========================================================================
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, this.initial = ''});

  final String title;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: DnkColors.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        widget.title,
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: DnkColors.textPrimary,
        ),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _submit(),
        style: const TextStyle(
          fontFamily: 'BeVietnamPro',
          fontSize: 14,
          color: DnkColors.textPrimary,
        ),
        cursorColor: DnkColors.gold,
        decoration: const InputDecoration(
          hintText: 'Ví dụ: Nhạc hay, Công thức…',
          hintStyle: TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 13,
            color: DnkColors.textTertiary,
          ),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: DnkColors.borderSoft),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: DnkColors.gold),
          ),
          counterStyle: TextStyle(
            fontSize: 9.5,
            color: DnkColors.textTertiary,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Huỷ'),
        ),
        TextButton(
          onPressed: _submit,
          child: const Text(
            'Lưu',
            style: TextStyle(color: DnkColors.goldBright),
          ),
        ),
      ],
    );
  }
}
