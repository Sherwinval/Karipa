import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PendingActivitySyncStore {
  const PendingActivitySyncStore();

  static const _key = 'pendingSyncActivities';
  static Future<void>? _pendingWrite;

  Future<List<Map<String, dynamic>>> load(String owner) async {
    await _pendingWrite;
    final prefs = await SharedPreferences.getInstance();
    return _entries(prefs)
        .where((entry) => entry['owner'] == owner)
        .map((entry) => entry['payload'] as Map<String, dynamic>)
        .toList();
  }

  Future<void> enqueue(String owner, Map<String, dynamic> payload) =>
      _update(owner, payload['idempotencyKey'] as String, payload);

  Future<void> remove(String owner, String key) => _update(owner, key, null);

  List<Map<String, dynamic>> _entries(SharedPreferences prefs) =>
      (prefs.getStringList(_key) ?? [])
          .map((entry) => jsonDecode(entry) as Map<String, dynamic>)
          .toList();

  Future<void> _update(
      String owner, String key, Map<String, dynamic>? payload) {
    final write = (_pendingWrite ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final entries = _entries(prefs)
        ..removeWhere((entry) =>
            entry['owner'] == owner &&
            entry['payload']['idempotencyKey'] == key);
      if (payload != null) entries.add({'owner': owner, 'payload': payload});
      if (!await prefs.setStringList(_key, entries.map(jsonEncode).toList())) {
        throw StateError('Could not update the offline activity queue.');
      }
    });
    final pending = write.then<void>((_) {}, onError: (Object _) {});
    _pendingWrite = pending;
    pending.whenComplete(() {
      if (identical(_pendingWrite, pending)) _pendingWrite = null;
    });
    return write;
  }
}
