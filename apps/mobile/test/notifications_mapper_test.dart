import 'package:dnk_radio/core/state/notification_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mapSocketNotification', () {
    test('reads the documented {notification: ...} envelope with actor', () {
      final notification = mapSocketNotification({
        'notification': {
          'id': 'n-1',
          'type': 'follow',
          'actor': {
            'id': 'u-1',
            'displayName': 'Lan Ngọc',
            'avatarUrl': '/uploads/a.jpg',
          },
          'body': 'đã theo dõi bạn',
          'read': false,
          'createdAt': '2026-10-27T10:00:00.000Z',
        },
      });

      expect(notification.id, 'n-1');
      expect(notification.type, 'follow');
      expect(notification.title, contains('Lan Ngọc'));
      expect(notification.body, contains('đã theo dõi'));
      expect(notification.read, isFalse);
      expect(notification.data['actorId'], 'u-1');
      expect(notification.data['actor'], isA<Map>());
    });

    test('tolerates a bare payload with event/message aliases and roomId', () {
      final notification = mapSocketNotification({
        'event': 'room_started',
        'message': 'vừa mở phòng Live',
        'roomId': 'room-9',
        'actor': {'id': 'u-2', 'displayName': 'Minh'},
      });

      expect(notification.type, 'room_live');
      expect(notification.body, contains('vừa mở phòng Live'));
      expect(notification.data['roomId'], 'room-9');
      expect(notification.title, contains('Minh'));
      expect(notification.id, isNotEmpty);
      expect(notification.createdAt, isNotNull);
    });

    test('fills Vietnamese defaults when title/body/ids are missing', () {
      final notification = mapSocketNotification(const {});

      expect(notification.type, 'system');
      expect(notification.title, isNotEmpty);
      expect(notification.body, isNotEmpty);
      expect(notification.id, startsWith('local-'));
      expect(notification.read, isFalse);
    });

    test('lifts postId/targetId and lifts read from isRead', () {
      final notification = mapSocketNotification({
        'notification': {
          'id': 'n-3',
          'type': 'post_like',
          'isRead': true,
          'targetId': 'post-1',
          'data': {'postId': 'post-1'},
        },
      });

      expect(notification.type, 'like');
      expect(notification.read, isTrue);
      expect(notification.data['targetId'], 'post-1');
    });

    test('reads type/actor/roomId when the backend nests them in data', () {
      final notification = mapSocketNotification({
        'notification': {
          'id': 'n-4',
          'data': {
            'type': 'new_follower',
            'actor': {'id': 'u-9', 'displayName': 'Thư'},
            'roomId': 'r-2',
          },
        },
      });

      expect(notification.type, 'follow');
      expect(notification.title, contains('Thư'));
      expect(notification.data['roomId'], 'r-2');
      expect(notification.data['actorId'], 'u-9');
    });

    test('lifts a nested room object id into data.roomId', () {
      final notification = mapSocketNotification({
        'event': 'room_started',
        'room': {'id': 'room-7', 'title': 'Đêm nhạc'},
        'actor': {'id': 'u-8', 'displayName': 'Ngọc'},
      });

      expect(notification.type, 'room_live');
      expect(notification.data['roomId'], 'room-7');
    });
  });

  group('normalizeNotificationType', () {
    test('maps backend event aliases onto the stable UI types', () {
      expect(normalizeNotificationType('new_follower'), 'follow');
      expect(normalizeNotificationType('post_like'), 'like');
      expect(normalizeNotificationType('post_comment'), 'comment');
      expect(normalizeNotificationType('room_started'), 'room_live');
      expect(normalizeNotificationType('gift_received'), 'gift');
      expect(normalizeNotificationType('seat_requested'), 'seat_request');
      expect(normalizeNotificationType('report_resolved'), 'report');
      expect(normalizeNotificationType('admin_warning'), 'warning');
      expect(normalizeNotificationType(null), 'system');
      expect(normalizeNotificationType(''), 'system');
    });

    test('keeps unknown types but strips separators', () {
      expect(normalizeNotificationType('Some-Event:Name'), 'some_event_name');
    });
  });
}
