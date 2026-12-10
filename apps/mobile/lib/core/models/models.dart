import 'dart:convert';

/// DNK Radio — domain models. These mirror `03-docs/API_CONTRACT.md` exactly.
/// Every model has `fromJson`. Nullable-by-design fields are nullable here too.

// --------------------------------------------------------------------------- json helpers
String _s(dynamic v, [String fallback = '']) => v is String ? v : (v == null ? fallback : '$v');
String? _sn(dynamic v) => v == null ? null : (v is String ? v : '$v');
int _i(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

int? _in(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

bool _b(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == 'true' || v == '1';
  return fallback;
}

DateTime? _dt(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true).toLocal();
  return DateTime.tryParse('$v')?.toLocal();
}

List<String> _strings(dynamic v) =>
    v is List ? v.map((e) => '$e').toList(growable: false) : const <String>[];

Map<String, dynamic> _map(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};

/// Immutable cursor page.
class Paged<T> {
  const Paged({this.items = const [], this.nextCursor});

  final List<T> items;
  final String? nextCursor;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;

  factory Paged.fromJson(Map<String, dynamic> json, T Function(Map<String, dynamic>) parse) {
    final raw = json['items'];
    return Paged<T>(
      items: raw is List
          ? raw.map((e) => parse(_map(e))).toList(growable: false)
          : const [],
      nextCursor: _sn(json['nextCursor']),
    );
  }

  static Paged<T> empty<T>() => Paged<T>();
}

// --------------------------------------------------------------------------- user
class User {
  const User({
    required this.id,
    required this.username,
    required this.displayName,
    this.bio,
    this.avatarUrl,
    this.coverUrl,
    this.role = 'user',
    this.provider,
    this.diamonds,
    this.isUnlimitedDiamonds = false,
    this.isVfxTestAccount = false,
    this.ghostMode = false,
    this.isBanned = false,
    this.banReason,
    this.level = 1,
    this.xp = 0,
    this.vipTier = 0,
    this.vipPoints = 0,
    this.vipRechargedDiamonds = 0,
    this.followerCount = 0,
    this.followingCount = 0,
    this.isFollowing = false,
    this.isOnline = false,
    this.isLive = false,
    this.liveRoomId,
    this.createdAt,
    this.lastSeenAt,
    this.lastLogoutAt,
    this.postsCount = 0,
  });

  final String id;
  final String username;
  final String displayName;
  final String? bio;
  final String? avatarUrl;
  final String? coverUrl;
  final String role;
  final String? provider;

  /// Only present when the record belongs to the caller (or an admin view).
  final int? diamonds;
  final bool isUnlimitedDiamonds;
  final bool isVfxTestAccount;
  final bool ghostMode;
  final bool isBanned;
  final String? banReason;
  final int level;
  final int xp;
  final int vipTier;
  final int vipPoints;
  final int vipRechargedDiamonds;
  final int followerCount;
  final int followingCount;
  final bool isFollowing;
  final bool isOnline;
  final bool isLive;
  final String? liveRoomId;
  final DateTime? createdAt;
  final DateTime? lastSeenAt;
  final DateTime? lastLogoutAt;
  final int postsCount;

  bool get isAdmin => role == 'admin' || role == 'superadmin';
  bool get isSuperAdmin => role == 'superadmin';

  /// Human balance label: `∞` for admin accounts.
  String get diamondsLabel => isUnlimitedDiamonds ? '∞' : (diamonds ?? 0).toString();

  /// Short id shown in search results: `#a1b2c3d4`.
  String get shortId => '#${id.length >= 8 ? id.substring(0, 8) : id}';

  String get initials {
    final src = displayName.trim().isNotEmpty ? displayName.trim() : username;
    if (src.isEmpty) return '?';
    final parts = src.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.characters(1);
    return (parts[0].characters(1) + parts[parts.length - 1].characters(1));
  }

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: _s(j['id']),
        username: _s(j['username']),
        displayName: _s(j['displayName'], _s(j['username'])),
        bio: _sn(j['bio']),
        avatarUrl: _sn(j['avatarUrl']),
        coverUrl: _sn(j['coverUrl']),
        role: _s(j['role'], 'user'),
        provider: _sn(j['provider']),
        diamonds: _in(j['diamonds']),
        isUnlimitedDiamonds: _b(j['isUnlimitedDiamonds']),
        isVfxTestAccount: _b(j['isVfxTestAccount']),
        ghostMode: _b(j['ghostMode']),
        isBanned: _b(j['isBanned']),
        banReason: _sn(j['banReason']),
        level: _i(j['level'], 1),
        xp: _i(j['xp']),
        vipTier: _i(j['vipTier']),
        vipPoints: _i(j['vipPoints']),
        vipRechargedDiamonds: _i(j['vipRechargedDiamonds']),
        followerCount: _i(j['followerCount']),
        followingCount: _i(j['followingCount']),
        isFollowing: _b(j['isFollowing']),
        isOnline: _b(j['isOnline']),
        isLive: _b(j['isLive']),
        liveRoomId: _sn(j['liveRoomId']),
        createdAt: _dt(j['createdAt']),
        lastSeenAt: _dt(j['lastSeenAt']),
        lastLogoutAt: _dt(j['lastLogoutAt']),
        postsCount: _i(j['postsCount']),
      );

  User copyWith({
    String? displayName,
    String? username,
    String? bio,
    String? avatarUrl,
    String? coverUrl,
    int? diamonds,
    bool? ghostMode,
    bool? isFollowing,
    int? followerCount,
    int? followingCount,
    bool? isOnline,
    bool? isLive,
    String? liveRoomId,
    DateTime? lastSeenAt,
    DateTime? lastLogoutAt,
    bool? isUnlimitedDiamonds,
    bool? isVfxTestAccount,
    int? vipTier,
    int? vipPoints,
    int? vipRechargedDiamonds,
  }) =>
      User(
        id: id,
        username: username ?? this.username,
        displayName: displayName ?? this.displayName,
        bio: bio ?? this.bio,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        coverUrl: coverUrl ?? this.coverUrl,
        role: role,
        provider: provider,
        diamonds: diamonds ?? this.diamonds,
        isUnlimitedDiamonds: isUnlimitedDiamonds ?? this.isUnlimitedDiamonds,
        isVfxTestAccount: isVfxTestAccount ?? this.isVfxTestAccount,
        ghostMode: ghostMode ?? this.ghostMode,
        isBanned: isBanned,
        banReason: banReason,
        level: level,
        xp: xp,
        vipTier: vipTier ?? this.vipTier,
        vipPoints: vipPoints ?? this.vipPoints,
        vipRechargedDiamonds: vipRechargedDiamonds ?? this.vipRechargedDiamonds,
        followerCount: followerCount ?? this.followerCount,
        followingCount: followingCount ?? this.followingCount,
        isFollowing: isFollowing ?? this.isFollowing,
        isOnline: isOnline ?? this.isOnline,
        isLive: isLive ?? this.isLive,
        liveRoomId: liveRoomId ?? this.liveRoomId,
        createdAt: createdAt,
        lastSeenAt: lastSeenAt ?? this.lastSeenAt,
        lastLogoutAt: lastLogoutAt ?? this.lastLogoutAt,
        postsCount: postsCount,
      );

  static User? tryParse(dynamic v) {
    if (v is Map) return User.fromJson(_map(v));
    return null;
  }
}

extension on String {
  String characters(int n) => length <= n ? toUpperCase() : substring(0, n).toUpperCase();
}

// --------------------------------------------------------------------------- seat
class Seat {
  const Seat({
    required this.index,
    required this.state,
    this.user,
    this.micMuted = false,
    this.hostMuted = false,
    this.locked = false,
  });

  final int index;
  final String state; // empty | occupied | requested | locked
  final User? user;
  final bool micMuted;
  final bool hostMuted;
  final bool locked;

  bool get isLocked => locked || state == 'locked';
  bool get isEmpty => state == 'empty' && !locked;
  bool get isOccupied => state == 'occupied';
  bool get isRequested => state == 'requested';
  bool get isMuted => micMuted || hostMuted;

  factory Seat.fromJson(Map<String, dynamic> j) => Seat(
        index: _i(j['index']),
        state: _s(j['state'], 'empty'),
        user: User.tryParse(j['user']),
        micMuted: _b(j['micMuted']),
        hostMuted: _b(j['hostMuted']),
        locked: _b(j['locked']) || _s(j['state']) == 'locked',
      );

  Seat copyWith({
    String? state,
    User? user,
    bool? micMuted,
    bool? hostMuted,
    bool? locked,
  }) => Seat(
        index: index,
        state: state ?? this.state,
        user: user ?? this.user,
        micMuted: micMuted ?? this.micMuted,
        hostMuted: hostMuted ?? this.hostMuted,
        locked: locked ?? this.locked,
      );

  static List<Seat> listFrom(dynamic v) => v is List
      ? v.map((e) => Seat.fromJson(_map(e))).toList(growable: false)
      : const <Seat>[];
}

// --------------------------------------------------------------------------- room
class Room {
  const Room({
    required this.id,
    required this.title,
    this.topic,
    this.coverUrl,
    this.dj,
    this.status = 'live',
    this.maxListeners = 100,
    this.listenerCount = 0,
    this.likeTotal = 0,
    this.giftDiamondTotal = 0,
    this.score = 0,
    this.seats = const [],
    this.startedAt,
    this.endedAt,
    this.tags = const [],
    this.announceJoin = true,
    this.expiresAtMs,
    this.djOnline = true,
    this.managerIds = const [],
  });

  final String id;
  final String title;
  final String? topic;
  final String? coverUrl;
  final User? dj;
  final String status;
  final int maxListeners;
  final int listenerCount;
  final int likeTotal;
  final int giftDiamondTotal;
  final int score;
  final List<Seat> seats;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final List<String> tags;
  /// Server-side switch: announce “X joined” in room chat / toast.
  final bool announceJoin;

  /// Unix-ms at which the server will force-end this room (v3.5.1 5-hour cap).
  ///
  /// Null when the room already ended or the backend predates the field, so
  /// every consumer must treat it as "no countdown known" rather than as zero.
  final int? expiresAtMs;

  /// True while the DJ holds a live socket (v7.0.0, additive).
  ///
  /// `status == 'live'` keeps being true for an abandoned room until the heartbeat
  /// cutoff or the reaper catches up, so a lobby tile drawn from `isLive` alone
  /// could point at a dead show. A backend that predates the field omits it and
  /// this defaults to true — i.e. the old behaviour, exactly.
  final bool djOnline;

  /// User IDs of room managers appointed by the DJ (v7.2, max 3).
  final List<String> managerIds;

  bool isManager(String? userId) =>
      userId != null && userId.isNotEmpty && managerIds.contains(userId);

  bool get isLive => status == 'live';

  /// `live` **and** the DJ is actually present right now.
  bool get isOnAir => isLive && djOnline;

  factory Room.fromJson(Map<String, dynamic> j) => Room(
        id: _s(j['id']),
        title: _s(j['title']),
        topic: _sn(j['topic']),
        coverUrl: _sn(j['coverUrl']),
        dj: User.tryParse(j['dj']),
        status: _s(j['status'], 'live'),
        maxListeners: _i(j['maxListeners'], 100),
        listenerCount: _i(j['listenerCount'] ?? j['viewerCount']),
        likeTotal: _i(j['likeTotal']),
        giftDiamondTotal: _i(j['giftDiamondTotal']),
        score: _i(j['score']),
        seats: Seat.listFrom(j['seats']),
        startedAt: _dt(j['startedAt']),
        endedAt: _dt(j['endedAt']),
        tags: _strings(j['tags']),
        announceJoin: j['announceJoin'] != false,
        expiresAtMs: j['expiresAtMs'] is num ? (j['expiresAtMs'] as num).toInt() : null,
        // Absent ⇒ true: an older backend never sent the field, and defaulting to
        // false would hide every room on a server that predates v7.0.0.
        djOnline: j['djOnline'] != false,
        managerIds: _strings(j['managerIds']),
      );
}

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.room,
    this.score = 0,
    this.likeTotal = 0,
    this.giftDiamondTotal = 0,
  });

  final int rank;
  final Room room;
  final int score;
  final int likeTotal;
  final int giftDiamondTotal;

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
        rank: _i(j['rank']),
        room: Room.fromJson(_map(j['room'])),
        score: _i(j['score']),
        likeTotal: _i(j['likeTotal']),
        giftDiamondTotal: _i(j['giftDiamondTotal']),
      );
}

/// A followed user who is currently live (the “Follow Live” rail).
class LiveFollow {
  const LiveFollow({required this.user, required this.roomId, required this.roomTitle, this.coverUrl});

  final User user;
  final String roomId;
  final String roomTitle;
  final String? coverUrl;

  factory LiveFollow.fromJson(Map<String, dynamic> j) => LiveFollow(
        user: User.fromJson(_map(j['user'])),
        roomId: _s(j['roomId']),
        roomTitle: _s(j['roomTitle']),
        coverUrl: _sn(j['coverUrl']),
      );
}

// --------------------------------------------------------------------------- chat
class GiftSummary {
  const GiftSummary({required this.code, required this.name, this.count = 1, this.receiver});

  final String code;
  final String name;
  final int count;
  final User? receiver;

  factory GiftSummary.fromJson(Map<String, dynamic> j) => GiftSummary(
        code: _s(j['code']),
        name: _s(j['name']),
        count: _i(j['count'], 1),
        receiver: User.tryParse(j['receiver']),
      );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.roomId,
    required this.type,
    this.text,
    this.imageUrl,
    this.user,
    this.gift,
    this.createdAt,
    this.pending = false,
  });

  final String id;
  final String roomId;
  final String type; // text | image | system | gift | join
  final String? text;
  final String? imageUrl;
  final User? user;
  final GiftSummary? gift;
  final DateTime? createdAt;

  /// Optimistic local echo — not yet confirmed by the server.
  final bool pending;

  bool get isSystem => type == 'system' || type == 'join';
  bool get isGift => type == 'gift';

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: _s(j['id']),
        roomId: _s(j['roomId']),
        type: _s(j['type'], 'text'),
        text: _sn(j['text']),
        imageUrl: _sn(j['imageUrl']),
        user: User.tryParse(j['user']),
        gift: j['gift'] == null ? null : GiftSummary.fromJson(_map(j['gift'])),
        createdAt: _dt(j['createdAt']),
      );

  ChatMessage copyWith({String? id, bool? pending, DateTime? createdAt}) => ChatMessage(
        id: id ?? this.id,
        roomId: roomId,
        type: type,
        text: text,
        imageUrl: imageUrl,
        user: user,
        gift: gift,
        createdAt: createdAt ?? this.createdAt,
        pending: pending ?? this.pending,
      );

  static ChatMessage system(String roomId, String text) => ChatMessage(
        id: 'sys-${DateTime.now().microsecondsSinceEpoch}',
        roomId: roomId,
        type: 'system',
        text: text,
        createdAt: DateTime.now(),
      );
}

// --------------------------------------------------------------------------- gifts
class GiftDef {
  const GiftDef({
    required this.code,
    required this.name,
    this.description,
    this.diamonds = 1,
    this.emoji = '🎁',
    this.effect = 'none',
    this.soundUrl,
    this.rarity = 'common',
    this.enabled = true,
    this.renderType = 'COMBO_TOAST',
    this.durationMs = 3000,
    this.priority = 1,
    this.audioVolume = 0.4,
  });

  final String code;
  final String name;
  final String? description;

  /// Price in diamonds (UI: "xu"). 1 diamond == 1 xu.
  final int diamonds;
  final String emoji;
  final String effect;
  final String? soundUrl;
  final String rarity;
  final bool enabled;

  /// COMBO_TOAST | MINI_ANIMATION | FULLSCREEN_ALPHA_VFX | ULTIMATE_VIP_VFX.
  final String renderType;
  final int durationMs;
  final int priority;
  final double audioVolume;

  /// New-contract aliases.
  String get id => code;
  int get price => diamonds;

  bool get isLegendary => rarity == 'legendary' || renderType == 'ULTIMATE_VIP_VFX';
  bool get hasFullscreenEffect => renderType != 'COMBO_TOAST';

  /// Tolerant parsing: accepts `code` or `id`, `diamonds` or `price`.
  factory GiftDef.fromJson(Map<String, dynamic> j) {
    final code = _s(j['code']).isNotEmpty ? _s(j['code']) : _s(j['id']);
    final dia = j['diamonds'] ?? j['price'];
    final vol = j['audioVolume'];
    return GiftDef(
      code: code,
      name: _s(j['name']),
      description: _sn(j['description']),
      diamonds: _i(dia, 1),
      emoji: _s(j['emoji'], '🎁'),
      effect: _s(j['effect'], 'none'),
      soundUrl: _sn(j['soundUrl']),
      rarity: _s(j['rarity'], 'common'),
      enabled: _b(j['enabled'], true),
      renderType: _s(j['renderType'], 'COMBO_TOAST'),
      durationMs: _i(j['durationMs'], 3000),
      priority: _i(j['priority'], 1),
      audioVolume: vol is num ? vol.toDouble() : 0.4,
    );
  }
}

class GiftEvent {
  const GiftEvent({
    required this.eventId,
    required this.roomId,
    required this.gift,
    required this.sender,
    required this.receiver,
    required this.startsAtMs,
    this.count = 1,
    this.durationMs = 3000,
    this.comboId,
    this.comboSeq,
    this.comboKey,
    this.comboCount,
    this.paidDiamonds = 0,
    this.discountPct = 0,
    this.bonusMultiplier = 1,
    this.luckyBonusDiamonds = 0,
  });

  final String eventId;
  final String roomId;
  final GiftDef gift;
  final User sender;
  final User receiver;
  final int startsAtMs;
  final int count;
  final int durationMs;
  final String? comboId;
  final int? comboSeq;

  /// Server combo key `roomId:senderId:receiverId:giftId` + authoritative count.
  final String? comboKey;
  final int? comboCount;
  final int paidDiamonds;
  final int discountPct;
  final int bonusMultiplier;
  final int luckyBonusDiamonds;

  bool get isLucky => bonusMultiplier > 1;

  /// Parses `gift:received`, `gift:play` (`v6` batch frame), and REST `event` payloads.
  factory GiftEvent.fromJson(Map<String, dynamic> j) {
    final giftMap = _map(j['gift']);
    final gift = GiftDef.fromJson(giftMap);
    final fallbackCode = _s(j['giftId']).isNotEmpty ? _s(j['giftId']) : _s(j['giftCode']);
    final resolvedGift = gift.code.isEmpty && fallbackCode.isNotEmpty
        ? GiftDef.fromJson(<String, dynamic>{
            ...giftMap,
            'id': fallbackCode,
            if (j['giftName'] != null && _s(giftMap['name']).isEmpty) 'name': j['giftName'],
            if ((j['diamonds'] ?? j['diamondCost']) != null && giftMap['diamonds'] == null && giftMap['price'] == null)
              'diamonds': j['diamonds'] ?? j['diamondCost'],
            if (j['durationMs'] != null && giftMap['durationMs'] == null) 'durationMs': j['durationMs'],
          })
        : gift;
    final senderMap = _map(j['sender']);
    final sender = senderMap.isNotEmpty
        ? User.fromJson(senderMap)
        : User(
            id: _s(j['senderId']),
            username: _s(j['senderId']),
            displayName: _s(j['senderName'], 'Thính giả'),
            avatarUrl: _sn(j['senderAvatar']),
          );
    final receiverMap = _map(j['receiver']);
    final receiver = receiverMap.isNotEmpty
        ? User.fromJson(receiverMap)
        : User(
            id: _s(j['receiverId']),
            username: _s(j['receiverId']),
            displayName: _s(j['receiverName'], 'DJ'),
          );
    final qty = _i(j['quantity'] ?? j['count'], 1);
    return GiftEvent(
      eventId: _s(j['eventId']),
      roomId: _s(j['roomId']),
      gift: resolvedGift,
      sender: sender,
      receiver: receiver,
      startsAtMs: _i(j['startsAtMs'] ?? j['serverTimestamp']),
      count: qty < 1 ? 1 : qty,
      durationMs: _i(j['durationMs'], resolvedGift.durationMs),
      comboId: _sn(j['comboId']),
      comboSeq: _in(j['comboSeq']),
      comboKey: _sn(j['comboKey']),
      comboCount: _in(j['comboCount']),
      paidDiamonds: _i(j['paidDiamonds'] ?? j['diamondCost'] ?? j['diamonds']),
      discountPct: _i(j['discountPct']),
      bonusMultiplier: _i(j['bonusMultiplier'], 1),
      luckyBonusDiamonds: _i(j['luckyBonusDiamonds']),
    );
  }
}
// --------------------------------------------------------------------------- wallet
class Transaction {
  const Transaction({
    required this.id,
    required this.type,
    required this.amount,
    this.balanceAfter = 0,
    this.description,
    this.counterparty,
    this.roomId,
    this.createdAt,
  });

  final String id;
  final String type;
  final int amount;
  final int balanceAfter;
  final String? description;
  final User? counterparty;
  final String? roomId;
  final DateTime? createdAt;

  bool get isCredit => amount >= 0;

  factory Transaction.fromJson(Map<String, dynamic> j) => Transaction(
        id: _s(j['id']),
        type: _s(j['type']),
        amount: _i(j['amount']),
        balanceAfter: _i(j['balanceAfter']),
        description: _sn(j['description']),
        counterparty: User.tryParse(j['counterparty']),
        roomId: _sn(j['roomId']),
        createdAt: _dt(j['createdAt']),
      );
}

class WalletInfo {
  const WalletInfo({
    this.diamonds = 0,
    this.isUnlimited = false,
    this.isVfxTestAccount = false,
    this.totalTopup = 0,
    this.totalSpent = 0,
    this.level = 1,
    this.xp = 0,
    this.vipTier = 0,
    this.vipRechargedDiamonds = 0,
    this.buybackFeePct = 30,
    this.minCashoutDiamonds = 50,
    this.legalDisclaimer = '',
  });

  final int diamonds;
  final bool isUnlimited;
  final bool isVfxTestAccount;
  final int totalTopup;
  final int totalSpent;
  final int level;
  final int xp;
  final int vipTier;
  final int vipRechargedDiamonds;
  final int buybackFeePct;
  final int minCashoutDiamonds;
  final String legalDisclaimer;

  String get label => isUnlimited ? '∞' : diamonds.toString();

  factory WalletInfo.fromJson(Map<String, dynamic> j) => WalletInfo(
        diamonds: _i(j['diamonds']),
        isUnlimited: _b(j['isUnlimited']),
        isVfxTestAccount: _b(j['isVfxTestAccount']),
        totalTopup: _i(j['totalTopup']),
        totalSpent: _i(j['totalSpent']),
        level: _i(j['level'], 1),
        xp: _i(j['xp']),
        vipTier: _i(j['vipTier']),
        vipRechargedDiamonds: _i(j['vipRechargedDiamonds']),
        buybackFeePct: _i(j['buybackFeePct'], 30),
        minCashoutDiamonds: _i(j['minCashoutDiamonds'], 50),
        legalDisclaimer: _s(j['legalDisclaimer']),
      );
}

class TopupPackage {
  const TopupPackage({
    required this.id,
    required this.name,
    required this.diamonds,
    this.bonus = 0,
    this.priceVnd = 0,
    this.priceLabel = '',
    this.badge,
  });

  final String id;
  final String name;
  final int diamonds;
  final int bonus;
  final int priceVnd;
  final String priceLabel;
  final String? badge;

  int get total => diamonds + bonus;

  factory TopupPackage.fromJson(Map<String, dynamic> j) => TopupPackage(
        id: _s(j['id']),
        name: _s(j['name']),
        diamonds: _i(j['diamonds']),
        bonus: _i(j['bonus']),
        priceVnd: _i(j['priceVnd']),
        priceLabel: _s(j['priceLabel']),
        badge: _sn(j['badge']),
      );
}

class TopupOrder {
  const TopupOrder({
    required this.id,
    required this.status,
    this.diamonds = 0,
    this.amountVnd = 0,
    this.paymentUrl,
    this.transferCode,
    this.receivedVnd,
    this.creditedDiamonds,
  });

  final String id;
  final String status; // completed | pending | failed
  final int diamonds;
  final int amountVnd;
  final String? paymentUrl;
  final String? transferCode;
  final int? receivedVnd;
  final int? creditedDiamonds;

  bool get isCompleted => status == 'completed';

  factory TopupOrder.fromJson(Map<String, dynamic> j) => TopupOrder(
        id: _s(j['id']),
        status: _s(j['status'], 'pending'),
        diamonds: _i(j['diamonds']),
        amountVnd: _i(j['amountVnd']),
        paymentUrl: _sn(j['paymentUrl']),
        transferCode: _sn(j['transferCode']),
        receivedVnd: _in(j['receivedVnd']),
        creditedDiamonds: _in(j['creditedDiamonds']),
      );
}

// --------------------------------------------------------------------------- social
class Post {
  const Post({
    required this.id,
    required this.author,
    this.content = '',
    this.mood = 'neutral',
    this.imageUrls = const [],
    this.likeCount = 0,
    this.commentCount = 0,
    this.likedByMe = false,
    this.createdAt,
    this.visibility = 'public',
    this.isLocked = false,
    this.savedByMe = false,
    this.editedAt,
    this.bouquetCount = 0,
    this.viewerSentBouquet = false,
  });

  final String id;
  final User author;
  final String content;
  final String mood;
  final List<String> imageUrls;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
  final DateTime? createdAt;

  /// v5.1.0 — `public` or `followers`. The server decides what the viewer may
  /// see; this field only drives the author-facing badge on the card.
  final String visibility;

  /// v5.1.0 — true when the post is followers-only and the viewer does not
  /// follow the author. The body is already withheld by the server, so this is
  /// the only thing a locked card has to render.
  final bool isLocked;

  /// Per-viewer flag: the post is in my saved shelf (server `PostDto.savedByMe`).
  final bool savedByMe;

  /// Set when the author edited the caption (`PATCH /posts/:id`).
  final DateTime? editedAt;

  /// v8.0.0 — 1 💎 non-refundable bouquet appreciation tips sent in comments.
  final int bouquetCount;
  final bool viewerSentBouquet;

  bool get isFollowersOnly => visibility == 'followers';
  bool get isEdited => editedAt != null;

  factory Post.fromJson(Map<String, dynamic> j) => Post(
        id: _s(j['id']),
        author: User.fromJson(_map(j['author'])),
        content: _s(j['content']),
        mood: _s(j['mood'], 'neutral'),
        imageUrls: _strings(j['imageUrls']),
        likeCount: _i(j['likeCount']),
        commentCount: _i(j['commentCount']),
        likedByMe: _b(j['likedByMe']),
        createdAt: _dt(j['createdAt']),
        visibility: _s(j['visibility'], 'public'),
        isLocked: _b(j['isLocked']),
        savedByMe: _b(j['savedByMe']),
        editedAt: _dt(j['editedAt']),
        bouquetCount: _i(j['bouquetCount']),
        viewerSentBouquet: _b(j['viewerSentBouquet']),
      );

  Post copyWith({
    bool? likedByMe,
    int? likeCount,
    int? commentCount,
    String? visibility,
    bool? isLocked,
    bool? savedByMe,
    String? content,
    DateTime? editedAt,
    int? bouquetCount,
    bool? viewerSentBouquet,
  }) => Post(
        id: id,
        author: author,
        content: content ?? this.content,
        mood: mood,
        imageUrls: imageUrls,
        likeCount: likeCount ?? this.likeCount,
        commentCount: commentCount ?? this.commentCount,
        likedByMe: likedByMe ?? this.likedByMe,
        createdAt: createdAt,
        visibility: visibility ?? this.visibility,
        isLocked: isLocked ?? this.isLocked,
        savedByMe: savedByMe ?? this.savedByMe,
        editedAt: editedAt ?? this.editedAt,
        bouquetCount: bouquetCount ?? this.bouquetCount,
        viewerSentBouquet: viewerSentBouquet ?? this.viewerSentBouquet,
      );
}

class Comment {
  const Comment({required this.id, required this.postId, required this.author, this.content = '', this.createdAt});

  final String id;
  final String postId;
  final User author;
  final String content;
  final DateTime? createdAt;

  factory Comment.fromJson(Map<String, dynamic> j) => Comment(
        id: _s(j['id']),
        postId: _s(j['postId']),
        author: User.fromJson(_map(j['author'])),
        content: _s(j['content']),
        createdAt: _dt(j['createdAt']),
      );
}

// --------------------------------------------------------------------------- moderation
class Report {
  const Report({
    required this.id,
    required this.targetType,
    required this.targetId,
    this.reporter,
    this.targetLabel = '',
    this.reason = 'other',
    this.description,
    this.screenshotUrl,
    this.status = 'pending',
    this.resolutionAction,
    this.adminNote,
    this.createdAt,
    this.resolvedAt,
  });

  final String id;
  final String targetType;
  final String targetId;
  final User? reporter;
  final String targetLabel;
  final String reason;
  final String? description;
  final String? screenshotUrl;
  final String status;
  final String? resolutionAction;
  final String? adminNote;
  final DateTime? createdAt;
  final DateTime? resolvedAt;

  bool get isPending => status == 'pending';

  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: _s(j['id']),
        targetType: _s(j['targetType']),
        targetId: _s(j['targetId']),
        reporter: User.tryParse(j['reporter']),
        targetLabel: _s(j['targetLabel']),
        reason: _s(j['reason'], 'other'),
        description: _sn(j['description']),
        screenshotUrl: _sn(j['screenshotUrl']),
        status: _s(j['status'], 'pending'),
        resolutionAction: _sn(j['resolutionAction']),
        adminNote: _sn(j['adminNote']),
        createdAt: _dt(j['createdAt']),
        resolvedAt: _dt(j['resolvedAt']),
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    this.title = '',
    this.body = '',
    this.data = const {},
    this.read = false,
    this.createdAt,
  });

  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic> data;
  final bool read;
  final DateTime? createdAt;

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: _s(j['id']),
        type: _s(j['type'], 'system'),
        title: _s(j['title']),
        body: _s(j['body']),
        data: _map(j['data']),
        read: _b(j['read']),
        createdAt: _dt(j['createdAt']),
      );
}

class AdminStats {
  const AdminStats({
    this.users = 0,
    this.liveRooms = 0,
    this.listeners = 0,
    this.diamondsInCirculation = 0,
    this.reportsPending = 0,
    this.reportsToday = 0,
    this.giftsToday = 0,
    this.topRooms = const [],
  });

  final int users;
  final int liveRooms;
  final int listeners;
  final int diamondsInCirculation;
  final int reportsPending;
  final int reportsToday;
  final int giftsToday;
  final List<Room> topRooms;

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
        users: _i(j['users']),
        liveRooms: _i(j['liveRooms']),
        listeners: _i(j['listeners']),
        diamondsInCirculation: _i(j['diamondsInCirculation']),
        reportsPending: _i(j['reportsPending']),
        reportsToday: _i(j['reportsToday']),
        giftsToday: _i(j['giftsToday']),
        topRooms: (j['topRooms'] is List)
            ? (j['topRooms'] as List).map((e) => Room.fromJson(_map(e))).toList(growable: false)
            : const [],
      );
}

class FeedbackItem {
  const FeedbackItem({
    required this.id,
    this.user,
    this.subject = '',
    this.content = '',
    this.contact,
    this.status = 'pending',
    this.createdAt,
  });

  final String id;
  final User? user;
  final String subject;
  final String content;
  final String? contact;
  final String status;
  final DateTime? createdAt;

  factory FeedbackItem.fromJson(Map<String, dynamic> j) => FeedbackItem(
        id: _s(j['id']),
        user: User.tryParse(j['user']),
        subject: _s(j['subject']),
        content: _s(j['content']),
        contact: _sn(j['contact']),
        status: _s(j['status'], 'pending'),
        createdAt: _dt(j['createdAt']),
      );
}

/// Raw JSON → `Map<String, dynamic>` (used for loosely-typed responses).
Map<String, dynamic> asMap(dynamic v) => v is String ? _map(jsonDecode(v)) : _map(v);
