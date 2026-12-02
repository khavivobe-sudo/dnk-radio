import 'package:dnk_radio/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('User', () {
    test('parses a full private user payload', () {
      final u = User.fromJson(const {
        'id': 'u-1',
        'username': 'lan_ngoc',
        'displayName': 'Lân Ngọc',
        'bio': 'xin chào',
        'avatarUrl': 'https://cdn/x.jpg',
        'role': 'superadmin',
        'provider': 'admin',
        'diamonds': 1250,
        'isUnlimitedDiamonds': true,
        'ghostMode': true,
        'level': 7,
        'xp': 3400,
        'followerCount': 12,
        'followingCount': 30,
        'isFollowing': true,
        'isLive': true,
        'liveRoomId': 'room-9',
        'createdAt': '2026-10-26T09:50:02.123Z',
      });

      expect(u.id, 'u-1');
      expect(u.displayName, 'Lân Ngọc');
      expect(u.role, 'superadmin');
      expect(u.isAdmin, isTrue);
      expect(u.isSuperAdmin, isTrue);
      expect(u.diamonds, 1250);
      expect(u.isUnlimitedDiamonds, isTrue);
      expect(u.diamondsLabel, '∞');
      expect(u.ghostMode, isTrue);
      expect(u.isLive, isTrue);
      expect(u.liveRoomId, 'room-9');
      expect(u.createdAt, isNotNull);
    });

    test('handles a sparse public payload without throwing', () {
      final u = User.fromJson(const {'id': 'u-2', 'username': 'bob'});
      expect(u.displayName, 'bob');
      expect(u.diamonds, isNull);
      expect(u.diamondsLabel, '0');
      expect(u.isAdmin, isFalse);
      expect(u.followerCount, 0);
    });

    test('shortId is a stable 8-char handle', () {
      final u = User.fromJson(const {'id': 'abcdef123456', 'username': 'x'});
      expect(u.shortId, '#abcdef12');
    });

    test('copyWith preserves untouched fields', () {
      const u = User(id: 'a', username: 'a', displayName: 'A', diamonds: 10, role: 'user');
      final u2 = u.copyWith(diamonds: 99, displayName: 'B');
      expect(u2.diamonds, 99);
      expect(u2.displayName, 'B');
      expect(u2.username, 'a');
      expect(u2.role, 'user');
    });
  });

  group('Room / Seat', () {
    test('parses seats and exposes helpers', () {
      final room = Room.fromJson(const {
        'id': 'r1',
        'title': 'Đêm nhạc',
        'status': 'live',
        'listenerCount': 12,
        'likeTotal': 1520,
        'score': 3920,
        'seats': [
          {'index': 0, 'state': 'occupied', 'user': {'id': 'u1', 'username': 'a', 'displayName': 'A'}, 'micMuted': true},
          {'index': 1, 'state': 'empty'},
          {'index': 2, 'state': 'requested', 'user': {'id': 'u2', 'username': 'b', 'displayName': 'B'}},
        ],
      });

      expect(room.isLive, isTrue);
      expect(room.seats.length, 3);
      expect(room.seats[0].isOccupied, isTrue);
      expect(room.seats[0].isMuted, isTrue);
      expect(room.seats[1].isEmpty, isTrue);
      expect(room.seats[2].isRequested, isTrue);
      expect(room.listenerCount, 12);
    });

    test('missing seats defaults to an empty list', () {
      final room = Room.fromJson(const {'id': 'r2', 'title': 'x'});
      expect(room.seats, isEmpty);
    });
  });

  group('ChatMessage', () {
    test('distinguishes system, join, gift and media messages', () {
      final sys = ChatMessage.fromJson(const {'id': '1', 'roomId': 'r', 'type': 'system', 'text': 'hi'});
      expect(sys.isSystem, isTrue);

      final join = ChatMessage.fromJson(const {
        'id': '2',
        'roomId': 'r',
        'type': 'join',
        'user': {'id': 'u', 'username': 'a', 'displayName': 'A'},
      });
      expect(join.isSystem, isTrue);

      final img = ChatMessage.fromJson(const {
        'id': '3',
        'roomId': 'r',
        'type': 'image',
        'imageUrl': 'https://cdn/a.png',
      });
      expect(img.imageUrl, 'https://cdn/a.png');
      expect(img.isSystem, isFalse);

      final gift = ChatMessage.fromJson(const {
        'id': '4',
        'roomId': 'r',
        'type': 'gift',
        'gift': {'code': 'hangnga', 'name': 'Hằng Nga', 'count': 3},
      });
      expect(gift.isGift, isTrue);
      expect(gift.gift?.code, 'hangnga');
      expect(gift.gift?.count, 3);
    });

    test('local echo marks a message pending', () {
      final m = ChatMessage(id: 'tmp', roomId: 'r', type: 'text', text: 'hello', pending: true);
      expect(m.pending, isTrue);
      expect(m.copyWith(pending: false).pending, isFalse);
    });
  });

  group('Gift', () {
    test('parses the 100-diamond legendary gift definition', () {
      final g = GiftDef.fromJson(const {
        'code': 'hangnga',
        'name': 'Hằng Nga nhảy múa dưới ánh trăng',
        'diamonds': 100,
        'effect': 'chang_e_fullscreen',
        'soundUrl': '/assets/audio/chang_e_moon.wav',
        'rarity': 'legendary',
      });
      expect(g.code, 'hangnga');
      expect(g.diamonds, 100);
      expect(g.hasFullscreenEffect, isTrue);
      expect(g.isLegendary, isTrue);
      expect(g.soundUrl, contains('chang_e_moon'));
    });

    test('parses a gift event with its synchronization anchor', () {
      final e = GiftEvent.fromJson(const {
        'eventId': 'ev-1',
        'roomId': 'r1',
        'gift': {'code': 'hangnga', 'name': 'Hằng Nga', 'diamonds': 100},
        'sender': {'id': 's1', 'username': 'sender', 'displayName': 'Sender'},
        'receiver': {'id': 'r-1', 'username': 'dj', 'displayName': 'DJ'},
        'startsAtMs': 1793000000123,
        'count': 1,
        'durationMs': 12000,
      });
      expect(e.eventId, 'ev-1');
      expect(e.startsAtMs, 1793000000123);
      expect(e.durationMs, 12000);
      expect(e.sender.id, 's1');
      expect(e.receiver.id, 'r-1');
    });
  });

  group('Wallet', () {
    test('unlimited wallet renders as ∞', () {
      final w = WalletInfo.fromJson(const {'diamonds': -1, 'isUnlimited': true, 'level': 9});
      expect(w.isUnlimited, isTrue);
      expect(w.label, '∞');
      expect(w.level, 9);
    });

    test('transaction sign helpers', () {
      final credit = Transaction.fromJson(const {'id': 't1', 'type': 'topup', 'amount': 500});
      final debit = Transaction.fromJson(const {'id': 't2', 'type': 'gift_sent', 'amount': -100});
      expect(credit.isCredit, isTrue);
      expect(debit.isCredit, isFalse);
    });

    test('topup package total includes the bonus', () {
      final p = TopupPackage.fromJson(const {'id': 'p1', 'name': 'Gói A', 'diamonds': 100, 'bonus': 20, 'priceVnd': 20000});
      expect(p.total, 120);
    });
  });

  group('Paged / Report / Notification', () {
    test('Paged reports whether more pages exist', () {
      final page = Paged<User>.fromJson(
        const {
          'items': [
            {'id': 'a', 'username': 'a'},
            {'id': 'b', 'username': 'b'},
          ],
          'nextCursor': 'abc',
        },
        User.fromJson,
      );
      expect(page.items.length, 2);
      expect(page.hasMore, isTrue);

      final last = Paged<User>.fromJson(const {'items': [], 'nextCursor': null}, User.fromJson);
      expect(last.hasMore, isFalse);
    });

    test('Report parses moderation state', () {
      final r = Report.fromJson(const {
        'id': 'rep1',
        'targetType': 'room',
        'targetId': 'r1',
        'reason': 'spam',
        'status': 'pending',
        'reporter': {'id': 'u1', 'username': 'a', 'displayName': 'A'},
      });
      expect(r.isPending, isTrue);
      expect(r.targetType, 'room');
      expect(r.reporter?.id, 'u1');
    });

    test('Notification parses read flag and data payload', () {
      final n = AppNotification.fromJson(const {
        'id': 'n1',
        'type': 'warning',
        'title': 'Cảnh cáo',
        'body': 'Nội dung vi phạm',
        'read': false,
        'data': {'roomId': 'r1'},
      });
      expect(n.type, 'warning');
      expect(n.read, isFalse);
      expect(n.data['roomId'], 'r1');
    });
  });

  group('AdminStats', () {
    test('parses dashboard counters and top rooms', () {
      final s = AdminStats.fromJson(const {
        'users': 8,
        'liveRooms': 3,
        'listeners': 42,
        'diamondsInCirculation': 9000,
        'reportsPending': 2,
        'reportsToday': 5,
        'giftsToday': 17,
        'topRooms': [
          {'id': 'r1', 'title': 'Top', 'likeTotal': 100},
        ],
      });
      expect(s.users, 8);
      expect(s.reportsPending, 2);
      expect(s.topRooms.length, 1);
      expect(s.topRooms.first.title, 'Top');
    });
  });
}
