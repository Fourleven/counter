import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/hosted_groups.dart';

/// Remember which connection hosts a room so switching connections does not
/// make its rooms disappear from the list. The gateway still owns the room;
/// this is only a client-side index of last seen rooms.
final class RoomHostRecord {
  const RoomHostRecord({
    required this.roomId,
    required this.name,
    required this.connectionId,
    required this.connectionLabel,
    required this.updatedAt,
    this.live = false,
  });

  final String roomId;
  final String name;
  final String connectionId;
  final String connectionLabel;
  final DateTime updatedAt;
  final bool live;

  Map<String, Object?> toJson() => {
    'room_id': roomId,
    'name': name,
    'connection_id': connectionId,
    'connection_label': connectionLabel,
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'live': live,
  };

  static RoomHostRecord? fromJson(Object? value) {
    if (value is! Map) return null;
    final roomId = value['room_id'];
    final name = value['name'];
    final connectionId = value['connection_id'];
    final connectionLabel = value['connection_label'];
    final updated = DateTime.tryParse(value['updated_at'] as String? ?? '');
    final live = value['live'] == true;
    if (roomId is! String ||
        roomId.isEmpty ||
        name is! String ||
        name.isEmpty ||
        connectionId is! String ||
        connectionId.isEmpty ||
        connectionLabel is! String ||
        updated == null) {
      return null;
    }
    return RoomHostRecord(
      roomId: roomId,
      name: name,
      connectionId: connectionId,
      connectionLabel: connectionLabel,
      updatedAt: updated,
      live: live,
    );
  }
}

final class RoomHostRegistry {
  static const _prefsKey = 'counter.room_host_registry.v1';
  static const _peerLabelsKey = 'counter.room_peer_labels.v1';

  static Future<Map<String, RoomHostRecord>> load(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return <String, RoomHostRecord>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String, RoomHostRecord>{};
      final out = <String, RoomHostRecord>{};
      for (final item in decoded) {
        final record = RoomHostRecord.fromJson(item);
        if (record != null) {
          out['${record.connectionId}:${record.roomId}'] = record;
        }
      }
      return out;
    } on FormatException {
      return <String, RoomHostRecord>{};
    }
  }

  static Future<Map<String, String>> loadPeerLabels(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(_peerLabelsKey);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      final out = <String, String>{};
      decoded.forEach((key, value) {
        if (key is String &&
            value is String &&
            key.isNotEmpty &&
            value.isNotEmpty) {
          out[key] = value;
        }
      });
      return out;
    } on FormatException {
      return <String, String>{};
    }
  }

  static Future<void> rememberPeerLabel(
    SharedPreferences prefs, {
    required String installationId,
    required String label,
  }) async {
    final id = installationId.trim();
    final name = label.trim();
    if (id.isEmpty || name.isEmpty) return;
    final existing = await loadPeerLabels(prefs);
    if (existing[id] == name) return;
    existing[id] = name;
    await prefs.setString(_peerLabelsKey, jsonEncode(existing));
  }

  static Future<void> remember(
    SharedPreferences prefs, {
    required String connectionId,
    required String connectionLabel,
    required Iterable<HostedGroupRoom> rooms,
    bool live = false,
  }) async {
    final existing = await load(prefs);
    final currentKeys = <String>{};
    for (final room in rooms) {
      if (room.disbanded) continue;
      final key = '$connectionId:${room.roomId}';
      currentKeys.add(key);
      existing[key] = RoomHostRecord(
        roomId: room.roomId,
        name: room.name,
        connectionId: connectionId,
        connectionLabel: connectionLabel,
        updatedAt: room.updatedAt,
        live: live,
      );
    }
    // Drop rooms this connection no longer lists; keep other connections.
    existing.removeWhere(
      (key, record) =>
          record.connectionId == connectionId && !currentKeys.contains(key),
    );
    final values = existing.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    await prefs.setString(
      _prefsKey,
      jsonEncode([for (final record in values) record.toJson()]),
    );
  }
}
