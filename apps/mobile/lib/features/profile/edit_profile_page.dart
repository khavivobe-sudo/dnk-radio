import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/models/models.dart';
import '../../core/state/auth_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import '../common/ui.dart';

/// Edit own profile: avatar & cover upload, display name, username and bio.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _displayName = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _bio = TextEditingController();

  String? _avatarUrl;
  String? _coverUrl;
  bool _saving = false;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthState>().user;
    if (user != null) {
      _displayName.text = user.displayName;
      _username.text = user.username;
      _bio.text = user.bio ?? '';
      _avatarUrl = user.avatarUrl;
      _coverUrl = user.coverUrl;
    }
  }

  @override
  void dispose() {
    _displayName.dispose();
    _username.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _upload({required bool avatar}) async {
    if (_uploading) return;
    Haptics.tap();
    setState(() => _uploading = true);
    try {
      final media = await pickAndUploadImage(
        context,
        purpose: avatar ? 'avatar' : 'cover',
        maxWidth: avatar ? 800 : 1600,
      );
      if (media == null || !mounted) return;
      setState(() {
        if (avatar) {
          _avatarUrl = media.url;
        } else {
          _coverUrl = media.url;
        }
      });
      // Immediately persist uploaded avatar/cover so users (especially on Web)
      // see their new photo saved right away even if they don't tap "Lưu".
      try {
        final updated = await context.api.updateProfile(
          avatarUrl: avatar ? media.url : null,
          coverUrl: avatar ? null : media.url,
        );
        if (!mounted) return;
        await context.read<AuthState>().applyUser(updated);
        if (!mounted) return;
        Haptics.impact();
        showSnack(context, avatar ? 'Đã cập nhật ảnh đại diện!' : 'Đã cập nhật ảnh bìa!');
      } on ApiException catch (e) {
        if (mounted) showSnack(context, e.friendly, isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final updated = await context.api.updateProfile(
        displayName: _displayName.text.trim(),
        username: _username.text.trim(),
        bio: _bio.text.trim(),
        avatarUrl: _avatarUrl,
        coverUrl: _coverUrl,
      );
      if (!mounted) return;
      await context.read<AuthState>().applyUser(updated);
      if (!mounted) return;
      Haptics.impact();
      showSnack(context, 'Đã cập nhật hồ sơ');
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      showSnack(context, e.friendly, isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthState>().user;
    return Scaffold(
      backgroundColor: DnkColors.ink,
      appBar: AppBar(title: const Text('Chỉnh sửa hồ sơ')),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            DnkSpacing.lg,
            DnkSpacing.sm,
            DnkSpacing.lg,
            30,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _coverAndAvatarHeader(user),
              const SizedBox(height: 22),
              const FieldLabel('Tên hiển thị', required: true),
              TextFormField(
                controller: _displayName,
                maxLength: 32,
                validator: validateDisplayName,
                style: const TextStyle(fontSize: 14.5),
                cursorColor: DnkColors.gold,
                decoration: const InputDecoration(
                  hintText: 'Tên mọi người gọi bạn',
                  prefixIcon: Icon(Icons.badge_outlined, size: 19),
                  counterStyle: TextStyle(
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const FieldLabel('Tên người dùng', required: true),
              TextFormField(
                controller: _username,
                maxLength: 24,
                validator: validateUsername,
                style: const TextStyle(fontSize: 14.5),
                cursorColor: DnkColors.gold,
                decoration: const InputDecoration(
                  hintText: 'vd: ten_cua_ban',
                  prefixText: '@',
                  prefixIcon: Icon(Icons.alternate_email_rounded, size: 19),
                  counterStyle: TextStyle(
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const FieldLabel('Giới thiệu'),
              TextFormField(
                controller: _bio,
                maxLength: 200,
                maxLines: 4,
                minLines: 3,
                style: const TextStyle(fontSize: 14.5, height: 1.5),
                cursorColor: DnkColors.gold,
                decoration: const InputDecoration(
                  hintText: 'Vài dòng về bạn và gu âm nhạc của bạn…',
                  counterStyle: TextStyle(
                    fontSize: 10.5,
                    color: DnkColors.textTertiary,
                  ),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 22),
              PrimaryButton(
                label: 'Lưu thay đổi',
                icon: Icons.check_rounded,
                loading: _saving,
                onPressed: _save,
              ),
              const SizedBox(height: 14),
              const Text(
                'Thay đổi tên người dùng có thể ảnh hưởng đến cách người khác tìm thấy bạn.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.5,
                  color: DnkColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverAndAvatarHeader(User? user) {
    // Keep the cover, overlapping avatar, camera badge, and action button
    // strictly inside this 222px Stack layout box so Flutter hit-testing never
    // clips the lower half of the avatar (previously positioned at bottom: -38
    // outside a 168px box, making the avatar & camera badge unclickable on Web).
    return SizedBox(
      height: 222,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 168,
            child: MouseRegion(
              cursor: _uploading
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.click,
              child: GestureDetector(
                key: const ValueKey('edit-profile-cover-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: _uploading ? null : () => _upload(avatar: false),
                child: ArchedPanel(
                  archRadius: 96,
                  bottomRadius: 16,
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [DnkColors.surface3, DnkColors.surface2],
                  ),
                  border: Border.all(
                    color: DnkColors.gold.withValues(alpha: 0.3),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RemoteImage(url: _coverUrl),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0x9908060A)],
                          ),
                        ),
                      ),
                      Center(
                        child: _uploading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: DnkColors.gold,
                                ),
                              )
                            : const _PickerHint(label: 'Đổi ảnh bìa'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            top: 126,
            child: MouseRegion(
              cursor: _uploading
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.click,
              child: GestureDetector(
                key: const ValueKey('edit-profile-avatar-tap'),
                behavior: HitTestBehavior.opaque,
                onTap: _uploading ? null : () => _upload(avatar: true),
                child: Stack(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: DnkColors.goldGradient,
                      ),
                      child: DnkAvatar(
                        imageUrl: context.api.absoluteUrl(_avatarUrl),
                        initials: userInitials,
                        size: 76,
                        borderColor: DnkColors.ink,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: DnkColors.surface3,
                          shape: BoxShape.circle,
                          border: Border.all(color: DnkColors.gold, width: 1.2),
                        ),
                        child: const Icon(
                          Icons.photo_camera_rounded,
                          size: 13,
                          color: DnkColors.goldBright,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 114,
            top: 172,
            right: 0,
            child: _avatarPicker(user),
          ),
        ],
      ),
    );
  }

  String get userInitials {
    final name = _displayName.text.trim();
    if (name.isEmpty) return '?';
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.characters.first.toUpperCase();
    }
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }

  Widget _avatarPicker(User? user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '@${user?.username ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'BeVietnamPro',
            fontSize: 12,
            color: DnkColors.textTertiary,
          ),
        ),
        const SizedBox(height: 6),
        MouseRegion(
          cursor: _uploading
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          child: GestureDetector(
            key: const ValueKey('edit-profile-avatar-btn'),
            behavior: HitTestBehavior.opaque,
            onTap: _uploading ? null : () => _upload(avatar: true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: DnkColors.gold.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: DnkColors.gold.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.photo_camera_outlined,
                    size: 13,
                    color: DnkColors.goldBright,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _uploading ? 'Đang tải ảnh…' : 'Đổi ảnh đại diện',
                    style: const TextStyle(
                      fontFamily: 'BeVietnamPro',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: DnkColors.goldBright,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PickerHint extends StatelessWidget {
  const _PickerHint({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(DnkRadius.pill),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.photo_library_outlined,
            size: 14,
            color: Colors.white,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
