import 'package:flutter/material.dart';

import 'hashtag_page.dart';
import 'saved_page.dart';

/// Opens the hashtag feed for [tag] (strips a leading `#`).
void openHashtag(BuildContext context, String tag) {
  final cleaned = tag.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
  if (cleaned.isEmpty) return;
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => HashtagPage(tag: cleaned)));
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
