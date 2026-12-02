import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_colors.dart';
import 'motion.dart';
import 'ui.dart';

/// Square post thumbnail for profile grids.
class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post, required this.onTap});

  final Post post;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = post.imageUrls.isNotEmpty;
    return PressableScale(
      onTap: onTap,
      scale: 0.95,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasImage)
            RemoteImage(url: post.imageUrls.first)
          else
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [DnkColors.surface3, DnkColors.surface2],
                ),
              ),
              child: Center(
                child: Text(
                  post.content,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'BeVietnamPro',
                    fontSize: 10.5,
                    height: 1.45,
                    color: DnkColors.textSecondary,
                  ),
                ),
              ),
            ),
          if (post.imageUrls.length > 1)
            const Positioned(
              top: 5,
              right: 5,
              child: Icon(
                Icons.collections_rounded,
                size: 14,
                color: Colors.white70,
              ),
            ),
        ],
      ),
    );
  }
}
