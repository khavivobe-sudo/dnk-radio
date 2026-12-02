import 'package:flutter/foundation.dart';

/// Tiny in-app event bus for social-graph changes.
///
/// Screens that stay alive side by side in the shell (Home rail, profile tabs)
/// use it to refresh without a navigation cycle: a follow/unfollow anywhere in
/// the app bumps [followChanged], and the Home rail reloads
/// `GET /users/following/live` in response.
class SocialEvents extends ChangeNotifier {
  SocialEvents._();

  static final SocialEvents instance = SocialEvents._();

  int _followNonce = 0;
  int _roomsNonce = 0;

  /// Increments whenever the viewer follows or unfollows someone.
  int get followNonce => _followNonce;

  /// Increments whenever a live room starts or ends (from the socket).
  int get roomsNonce => _roomsNonce;

  void followChanged() {
    _followNonce++;
    notifyListeners();
  }

  void roomsChanged() {
    _roomsNonce++;
    notifyListeners();
  }
}
