import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../profile/user_profile_page.dart';
import '../search/search_page.dart';
import 'hashtag_page.dart';
import 'saved_page.dart';

/// Opens the hashtag feed for [tag] (strips a leading `#`).
void openHashtag(BuildContext context, String tag) {
  final cleaned = tag.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
  if (cleaned.isEmpty) return;
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => HashtagPage(tag: cleaned)));
}

/// Resolves an `@username` mention to a user profile (or falls back to Search).
Future<void> openMention(BuildContext context, String username) async {
  final cleaned = username.trim().replaceFirst(RegExp(r'^@'), '');
  if (cleaned.isEmpty) return;
  final nav = Navigator.of(context);
  try {
    final matches = await context.api.searchUsers(cleaned, limit: 8);
    final exact = matches.where(
      (u) => u.username.toLowerCase() == cleaned.toLowerCase(),
    );
    final target = exact.isNotEmpty
        ? exact.first
        : (matches.length == 1 ? matches.first : null);
    if (!context.mounted) return;
    if (target != null) {
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => UserProfilePage(userId: target.id),
        ),
      );
      return;
    }
  } catch (_) {
    // Fall back to search below when offline/unresolved.
  }
  if (!context.mounted) return;
  await nav.push(
    MaterialPageRoute<void>(builder: (_) => SearchPage(initialQuery: cleaned)),
  );
}

/// Opens the named saved-post collections ("Bộ sưu tập").
///
/// The flat "everything I saved" grid is [IgCollectionPage] with
/// `IgCollectionMode.saved`; this is the filing layer above it.
void openSavedCollections(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const SavedPage()),
  );
}
