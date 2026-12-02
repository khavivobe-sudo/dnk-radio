import 'package:flutter/material.dart';

import '../../core/app_services.dart';

/// Real, server-computed presence summary (`GET /api/v1/presence`, or the
/// `presence:update` socket event which shares the exact same shape).
class LobbyPresence {
  const LobbyPresence({
    required this.totalOnline,
    required this.inRooms,
    required this.listeners,
    required this.djs,
  });

  const LobbyPresence.empty()
    : totalOnline = 0,
      inRooms = 0,
      listeners = 0,
      djs = 0;

  final int totalOnline;
  final int inRooms;
  final int listeners;
  final int djs;

  bool get isEmpty => totalOnline == 0 && inRooms == 0;

  factory LobbyPresence.fromJson(Map<String, dynamic> json) {
    final source = json['presence'] is Map
        ? Map<String, dynamic>.from(json['presence'] as Map)
        : json;
    int read(String key) => (source[key] as num?)?.toInt() ?? 0;
    return LobbyPresence(
      totalOnline: read('totalOnline'),
      inRooms: read('inRooms'),
      listeners: read('listeners'),
      djs: read('djs'),
    );
  }
}

/// Fallback presence fetch (the socket keeps it live; this only seeds the
/// number on cold start or after a reconnect). Returns `null` on any failure.
Future<LobbyPresence?> fetchLobbyPresence(BuildContext context) async {
  try {
    final json = await context.api.raw('GET', '/api/v1/presence', auth: false);
    return LobbyPresence.fromJson(json);
  } catch (_) {
    return null;
  }
}
