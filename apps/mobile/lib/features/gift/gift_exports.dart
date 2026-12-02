/// Public surface of the gift feature.
///
/// The live room imports **only** this file:
///
/// ```dart
/// import 'package:dnk_radio/features/gift/gift_exports.dart';
/// ```
///
/// It re-exports the bottom-sheet catalog, the synchronized full-screen effect
/// host, the in-room celebration banner and the gift audio service — the exact
/// four symbols agreed with `fe-live`.
library;

export 'gift_banner.dart';
export 'gift_catalog_sheet.dart';
export 'gift_combo_layer.dart';
export 'gift_effect_host.dart';
export 'gift_sound_service.dart';
