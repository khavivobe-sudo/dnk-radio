import 'package:dnk_radio/core/platform/app_links.dart';
import 'package:flutter_test/flutter_test.dart';

/// v5.1.0 — `dnkradio://live/<roomId>` / `app://live/<roomId>`.
///
/// The manifest filter existed before this change but nothing on the Dart side
/// read the intent, so a shared room link only foregrounded the app. These pin
/// the parse rules that decide where a tap actually lands.
void main() {
  group('AppLinks.roomIdOf', () {
    test('reads the room id from both accepted schemes', () {
      expect(AppLinks.roomIdOf('dnkradio://live/abc-123'), 'abc-123');
      expect(AppLinks.roomIdOf('app://live/abc-123'), 'abc-123');
    });

    test('tolerates surrounding whitespace and a trailing slash', () {
      expect(AppLinks.roomIdOf('  dnkradio://live/abc-123  '), 'abc-123');
      expect(AppLinks.roomIdOf('dnkradio://live/abc-123/'), 'abc-123');
    });

    test('rejects anything that is not a live-room link', () {
      expect(AppLinks.roomIdOf(null), isNull);
      expect(AppLinks.roomIdOf(''), isNull);
      expect(AppLinks.roomIdOf('   '), isNull);
      // Right scheme, wrong host.
      expect(AppLinks.roomIdOf('dnkradio://post/abc'), isNull);
      // Right host, no id.
      expect(AppLinks.roomIdOf('dnkradio://live/'), isNull);
      expect(AppLinks.roomIdOf('dnkradio://live'), isNull);
      // An http link must never be treated as an app link.
      expect(AppLinks.roomIdOf('https://example.com/live/abc'), isNull);
      // Not a URI at all.
      expect(AppLinks.roomIdOf('not a link'), isNull);
    });

    test('a room id that happens to look like a scheme is still just an id', () {
      // `Uri` would read `a:b` as a scheme, so the host check is what keeps this
      // honest — it must not become "open room b".
      expect(AppLinks.roomIdOf('dnkradio://live/a:b'), 'a:b');
    });
  });

  group('AppLinks pending link', () {
    test('starts empty and is consumed exactly once', () {
      final links = AppLinks.instance;
      links.consume();
      expect(links.pendingRoom.value, isNull);
      // `consume` on an empty pending link is a no-op, not an error.
      links.consume();
      expect(links.pendingRoom.value, isNull);
    });
  });
}
