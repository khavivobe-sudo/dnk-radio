import 'package:flutter/material.dart';

import '../../core/app_services.dart';

/// Real, server-computed presence summary (`GET /api/v1/presence` and the
/// `presence:update` socket event share this exact shape).
class CourtyardPresence {
  const CourtyardPresence({
    required this.totalOnline,
    required this.inRooms,
    required this.listeners,
    required this.djs,
  });

  const CourtyardPresence.empty()
    : totalOnline = 0,
      inRooms = 0,
      listeners = 0,
      djs = 0;

  final int totalOnline;
  final int inRooms;
  final int listeners;
  final int djs;

  bool get isEmpty => totalOnline == 0 && inRooms == 0;

  factory CourtyardPresence.fromJson(Map<String, dynamic> json) {
    final source = json['presence'] is Map
        ? Map<String, dynamic>.from(json['presence'] as Map)
        : json;
    int read(String key) => (source[key] as num?)?.toInt() ?? 0;
    return CourtyardPresence(
      totalOnline: read('totalOnline'),
      inRooms: read('inRooms'),
      listeners: read('listeners'),
      djs: read('djs'),
    );
  }
}

/// One real activity line for the courtyard ticker (`GET /api/v1/rooms/now`).
class CourtyardActivity {
  const CourtyardActivity({
    required this.text,
    this.type = '',
    this.roomId,
    this.at,
  });

  final String text;
  final String type;
  final String? roomId;
  final DateTime? at;

  static CourtyardActivity? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final text = '${map['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    return CourtyardActivity(
      text: text,
      type: '${map['type'] ?? ''}',
      roomId: map['roomId'] == null ? null : '${map['roomId']}',
      at: DateTime.tryParse('${map['at'] ?? ''}')?.toLocal(),
    );
  }
}

/// The live courtyard feed: real presence + real recent activity.
class CourtyardFeed {
  const CourtyardFeed({required this.presence, required this.activity});

  const CourtyardFeed.empty()
    : presence = const CourtyardPresence.empty(),
      activity = const [];

  final CourtyardPresence presence;
  final List<CourtyardActivity> activity;
}

/// Fetches the courtyard feed (presence + recent real events).
///
/// Both endpoints are additive and optional: a failure of either one simply
/// falls back to the locally derived lines, so the Home can never break because
/// of presence.
Future<CourtyardFeed> loadCourtyardFeed(BuildContext context) async {
  final api = context.api;
  CourtyardPresence presence = const CourtyardPresence.empty();
  List<CourtyardActivity> activity = const [];

  await Future.wait<void>([
    () async {
      try {
        presence = CourtyardPresence.fromJson(
          await api.raw('GET', '/api/v1/presence', auth: false),
        );
      } catch (_) {
        // Presence is a nicety; local listener counts still drive the scene.
      }
    }(),
    () async {
      try {
        final json = await api.raw('GET', '/api/v1/rooms/now');
        final rawItems = json['items'];
        if (rawItems is List) {
          activity = rawItems
              .map(CourtyardActivity.tryParse)
              .whereType<CourtyardActivity>()
              .take(10)
              .toList(growable: false);
        }
      } catch (_) {
        // Fall back to the locally derived ambient lines.
      }
    }(),
  ]);

  return CourtyardFeed(presence: presence, activity: activity);
}
