import 'package:dnk_radio/features/social/social_v390_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Structural tests for the v3.9.0 community upgrade (polls, reposts,
/// communities, trending topics).
///
/// What is asserted here is the part that decides whether the UI can render at
/// all: tolerant parsing. Every model may receive an old backend's payload (no
/// `poll` key), a null, or a malformed value — none of those may throw, because
/// an exception inside a feed build would take the whole screen down.
void main() {
  group('PostPoll', () {
    Map<String, dynamic> pollJson({int totalVotes = 0, String? myOptionId}) => {
          'postId': 'p1',
          'question': 'Thể loại nào tối nay?',
          'totalVotes': totalVotes,
          'myOptionId': myOptionId,
          'closed': false,
          'endsAt': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
          'options': [
            {'id': 'o1', 'text': 'Nhạc trữ tình', 'votes': 3, 'percent': 60, 'position': 0},
            {'id': 'o2', 'text': 'EDM', 'votes': 2, 'percent': 40, 'position': 1},
          ],
        };

    test('parses a poll and sorts options by position', () {
      final poll = PostPoll.tryParse(pollJson(totalVotes: 5));
      expect(poll, isNotNull);
      expect(poll!.question, 'Thể loại nào tối nay?');
      expect(poll.totalVotes, 5);
      expect(poll.options.length, 2);
      expect(poll.options.first.text, 'Nhạc trữ tình');
      expect(poll.options.first.fraction, closeTo(0.6, 0.001));
      expect(poll.hasVoted, isFalse);
      expect(poll.showsResults, isFalse, reason: 'results hide until you vote');
      expect(poll.canVote, isTrue);
    });

    test('a voted poll shows results and its own choice', () {
      final poll = PostPoll.tryParse(pollJson(totalVotes: 5, myOptionId: 'o2'))!;
      expect(poll.hasVoted, isTrue);
      expect(poll.showsResults, isTrue);
      expect(poll.myOptionId, 'o2');
    });

    test('tolerates null / missing / malformed payloads', () {
      expect(PostPoll.tryParse(null), isNull);
      expect(PostPoll.tryParse(<String, dynamic>{}), isNull);
      expect(PostPoll.tryParse({'question': 'x'}), isNull, reason: 'needs at least two options');
      expect(
        PostPoll.tryParse({
          'question': 'x',
          'options': [
            {'id': 'a', 'text': 'A'},
            {'id': 'b', 'text': 'B'},
          ],
        }),
        isNotNull,
      );
    });

    test('withVote mirrors the server rule: first vote adds, change moves', () {
      // A fresh poll: zero votes, so the increments are unambiguous.
      final created = PostPoll.tryParse({
        'postId': 'p1',
        'question': 'Chọn một',
        'totalVotes': 0,
        'myOptionId': null,
        'closed': false,
        'options': [
          {'id': 'o1', 'text': 'A', 'votes': 0, 'percent': 0, 'position': 0},
          {'id': 'o2', 'text': 'B', 'votes': 0, 'percent': 0, 'position': 1},
        ],
      })!;
      final firstVote = created.withVote('o2');
      expect(firstVote.totalVotes, 1, reason: 'a first vote increments the total');
      expect(firstVote.myOptionId, 'o2');
      expect(firstVote.options[1].votes, 1);
      expect(firstVote.options[1].percent, 100);

      final changed = firstVote.withVote('o1');
      expect(changed.totalVotes, 1, reason: 'changing an answer keeps the total');
      expect(changed.myOptionId, 'o1');
      expect(changed.options[0].votes, 1);
      expect(changed.options[1].votes, 0);

      // Voting the same option twice is a no-op.
      expect(changed.withVote('o1'), same(changed));
    });

    test('timeLeftLabel is a human label, null once closed', () {
      final open = PostPoll.tryParse(pollJson())!;
      expect(open.timeLeftLabel, isNotNull);
      final closed = PostPoll.tryParse({...pollJson(), 'closed': true})!;
      expect(closed.timeLeftLabel, isNull);
      expect(closed.canVote, isFalse);
      expect(closed.showsResults, isTrue, reason: 'everyone sees the result once closed');
    });
  });

  group('RepostContext / RepostResult', () {
    test('parses a plain repost and a quote', () {
      final plain = RepostContext.tryParse(
        {
          'repostOf': {
            'id': 'orig',
            'author': {'id': 'u1', 'username': 'alice', 'displayName': 'Alice'},
            'content': 'Bài gốc',
          },
          'quoteText': null,
          'repostCount': 2,
        },
        postId: 'r1',
      );
      expect(plain, isNotNull);
      expect(plain!.isPlainRepost, isTrue);
      expect(plain.original?.id, 'orig');
      expect(plain.repostCount, 2);

      final quote = RepostContext.tryParse(
        {
          'repostOf': {
            'id': 'orig',
            'author': {'id': 'u1', 'username': 'alice', 'displayName': 'Alice'},
          },
          'quoteText': 'Đồng ý!',
        },
        postId: 'r2',
      );
      expect(quote!.isQuote, isTrue);
      expect(quote.quoteText, 'Đồng ý!');
    });

    test('an ordinary post has no repost context', () {
      expect(RepostContext.tryParse(null, postId: 'p'), isNull);
    });

    test('RepostResult parses the server response including an idempotent replay', () {
      final created = RepostResult.parse({'created': true, 'repostCount': 1});
      expect(created.created, isTrue);
      expect(created.repostCount, 1);

      final replay = RepostResult.parse({'created': false, 'repostCount': 1});
      expect(replay.created, isFalse);
    });
  });

  group('Community', () {
    Map<String, dynamic> communityJson({bool isMember = false, String? role}) => {
          'id': 'c1',
          'slug': 'nhac-tru-tinh',
          'name': 'Nhạc Trữ Tình',
          'description': 'Nơi chia sẻ nhạc trữ tình',
          'memberCount': 42,
          'postCount': 7,
          'isPublic': true,
          'isMember': isMember,
          'myRole': role,
          'owner': {'id': 'u1', 'username': 'alice', 'displayName': 'Alice'},
        };

    test('parses a community and derives its role flags', () {
      final member = Community.tryParse(communityJson(isMember: true, role: 'member'))!;
      expect(member.name, 'Nhạc Trữ Tình');
      expect(member.memberLabel, '42 thành viên');
      expect(member.isMember, isTrue);
      expect(member.isOwner, isFalse);
      expect(member.canModerate, isFalse);
      expect(member.owner?.displayName, 'Alice');

      final owner = Community.tryParse(communityJson(isMember: true, role: 'owner'))!;
      expect(owner.isOwner, isTrue);
      expect(owner.canModerate, isTrue);
    });

    test('accent is deterministic from the slug', () {
      final a = Community.tryParse(communityJson())!;
      final b = Community.tryParse(communityJson())!;
      expect(a.accent, b.accent, reason: 'the same group always gets the same colour');
    });

    test('copyWith flips membership for the optimistic update', () {
      final before = Community.tryParse(communityJson())!;
      final joined = before.copyWith(isMember: true, memberCount: 43, myRole: 'member');
      expect(joined.isMember, isTrue);
      expect(joined.memberCount, 43);
      expect(joined.myRole, 'member');
      expect(joined.slug, before.slug);
    });

    test('tolerates missing fields and rejects an unusable row', () {
      expect(Community.tryParse(null), isNull);
      expect(Community.tryParse({'id': 'x'}), isNull, reason: 'needs id + slug + name');
      final minimal = Community.tryParse({'id': 'x', 'slug': 's', 'name': 'N'})!;
      expect(minimal.memberCount, 0);
      expect(minimal.isPublic, isTrue);
      expect(minimal.isMember, isFalse);
    });

    test('CommunityPage.fromJson parses a page and its cursor', () {
      final page = CommunityPage.fromJson({
        'items': [communityJson(), communityJson()],
        'nextCursor': 'abc',
      });
      expect(page.items.length, 2);
      expect(page.hasMore, isTrue);
      expect(CommunityPage.fromJson({'items': []}).hasMore, isFalse);
    });

    test('CommunityFeedPage parses the group and its posts', () {
      final page = CommunityFeedPage.fromJson({
        'community': communityJson(),
        'items': [
          {
            'id': 'p1',
            'author': {'id': 'u1', 'username': 'alice', 'displayName': 'Alice'},
            'content': 'Bài đầu tiên',
            'likeCount': 3,
            'commentCount': 1,
          },
        ],
      });
      expect(page.community.name, 'Nhạc Trữ Tình');
      expect(page.items.length, 1);
      expect(page.items.first.content, 'Bài đầu tiên');
    });
  });

  group('Trending topics', () {
    test('parses topics with momentum and a sample post', () {
      final payload = TrendingTopicsPayload.fromJson({
        'region': 'vn',
        'regionApplied': false,
        'fallbackReason': 'no_geo_data',
        'window': '7d',
        'items': [
          {
            'tag': 'nhạctrữtình',
            'postCount': 24,
            'delta': 5,
            'direction': 'up',
            'samplePost': {
              'id': 'p1',
              'author': {'id': 'u1', 'username': 'alice', 'displayName': 'Alice'},
              'content': 'Bài nổi bật',
            },
          },
        ],
      });
      expect(payload.region, 'vn');
      expect(payload.regionApplied, isFalse);
      expect(payload.items.length, 1);
      final topic = payload.items.first;
      expect(topic.tag, 'nhạctrữtình');
      expect(topic.isRising, isTrue);
      expect(topic.display, startsWith('#'));
      expect(topic.samplePost?.id, 'p1');
    });

    test('the region note is honest about the missing geo data', () {
      final withFallback = TrendingTopicsPayload.fromJson({'fallbackReason': 'no_geo_data'});
      expect(withFallback.regionNote, contains('toàn cầu'));
      final global = TrendingTopicsPayload.fromJson({'regionApplied': false});
      expect(global.regionNote, isNull, reason: 'no fallback happened, so there is nothing to say');
    });

    test('direction is derived from delta when omitted', () {
      final up = TrendingTopic.tryParse({'tag': 'x', 'delta': 3})!;
      expect(up.direction, 'up');
      final down = TrendingTopic.tryParse({'tag': 'x', 'delta': -3})!;
      expect(down.direction, 'down');
      final flat = TrendingTopic.tryParse({'tag': 'x'})!;
      expect(flat.direction, 'flat');
    });

    test('tolerates an empty or malformed payload', () {
      expect(TrendingTopicsPayload.fromJson({}).items, isEmpty);
      expect(TrendingTopic.tryParse(null), isNull);
      expect(TrendingTopic.tryParse({'tag': ''}), isNull);
    });
  });
}
