import 'package:flutter/foundation.dart';

/// Change bus for the Instagram layer so independent surfaces refresh together:
/// the feed's stories rail, saved/archive pages, profile counts and comment
/// threads all listen here instead of polling.
class IgEvents extends ChangeNotifier {
  IgEvents._();

  static final IgEvents instance = IgEvents._();

  int _storiesRevision = 0;
  int _savesRevision = 0;
  int _archiveRevision = 0;
  int _commentsRevision = 0;

  int get storiesRevision => _storiesRevision;
  int get savesRevision => _savesRevision;
  int get archiveRevision => _archiveRevision;
  int get commentsRevision => _commentsRevision;

  void storyPublished() {
    _storiesRevision++;
    notifyListeners();
  }

  void storyViewed() {
    _storiesRevision++;
    notifyListeners();
  }

  void savesChanged() {
    _savesRevision++;
    notifyListeners();
  }

  void archiveChanged() {
    _archiveRevision++;
    notifyListeners();
  }

  void commentsChanged() {
    _commentsRevision++;
    notifyListeners();
  }
}
