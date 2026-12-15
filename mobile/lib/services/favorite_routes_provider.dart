import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/route_model.dart';
import 'auth_service.dart';
import 'device_connectivity.dart';

class FavoriteRoutesProvider extends ChangeNotifier {
  FavoriteRoutesProvider(this.auth, {http.Client? client})
      : _client = client ?? http.Client() {
    auth.addListener(_authChanged);
    unawaited(auth.initialized.then((_) => loadFavorites()));
  }

  final AuthService auth;
  final http.Client _client;
  static const storageKey = 'guestFavoriteRoutes';
  List<PathRoute> _favorites = [];
  List<PathRoute> get favorites => List.unmodifiable(_favorites);
  bool loading = true;
  bool saving = false;
  String? error;
  String? _session;
  int _version = 0;
  bool _disposed = false;
  String get _currentSession => auth.isAuthenticated
      ? '${auth.sessionGeneration}:${auth.email ?? auth.userId}'
      : 'guest';
  String? get _token => auth.isAuthenticated ? auth.token : null;
  String get _storageKey =>
      _token == null ? storageKey : 'favoriteRoutes.${auth.recordingOwner}';

  void _authChanged() {
    if (_session != _currentSession) unawaited(loadFavorites());
  }

  String _geometryKey(PathRoute route) => jsonEncode(
      route.coordinates.map((p) => [p.longitude, p.latitude]).toList());

  bool _matches(PathRoute saved, PathRoute route) =>
      saved.id == route.id ||
      (saved.coordinates.length >= 2 &&
          route.coordinates.length >= 2 &&
          _geometryKey(saved) == _geometryKey(route));

  bool isFavorite(PathRoute route) =>
      _favorites.any((saved) => _matches(saved, route));

  Future<Map<String, dynamic>> _request(
      String method, String path, String token,
      [Map<String, dynamic>? body]) async {
    final response = await ApiConfig.sendAuthenticated(
        path,
        (uri, requestToken) => _client
            .send(
              http.Request(method, uri)
                ..headers.addAll({
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $requestToken'
                })
                ..body = body == null ? '' : jsonEncode(body),
            )
            .then(http.Response.fromStream),
        token: token);
    final data = jsonDecode(response.body);
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data is! Map<String, dynamic> ||
        data['success'] != true) {
      throw Exception(data is Map
          ? data['message'] ?? 'Favorites request failed'
          : 'Invalid favorites response');
    }
    return data;
  }

  Future<void> loadFavorites() async {
    if (_disposed) return;
    final session = _currentSession;
    if (saving && session == _session) return;
    final version = ++_version;
    if (_session != session) {
      _favorites = [];
      saving = false;
    }
    _session = session;
    final token = _token;
    final key = _storageKey;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getStringList(key);
      final offline = token == null || await DeviceConnectivity.isOffline();
      if (_disposed || version != _version) return;
      if (cached != null) {
        _favorites = _parseRoutes(cached.map(jsonDecode));
        loading = false;
        notifyListeners();
      }
      if (offline) return;
      final rows = (await _request('GET', '/routes', token))['routes'] as List;
      if (_disposed || version != _version) return;
      _favorites = _parseRoutes(rows);
      await _persistFavorites(key);
    } catch (e) {
      if (!_disposed && version == _version) error = e.toString();
    } finally {
      if (!_disposed && version == _version) {
        loading = false;
        notifyListeners();
      }
    }
  }

  List<PathRoute> _parseRoutes(Iterable<dynamic> rows) => rows
      .map((row) => PathRoute.fromJson(Map<String, dynamic>.from(row as Map)))
      .toList();

  Future<void> _persistFavorites(String key) async {
    final rows = _favorites.map((r) => jsonEncode(r.toJson())).toList();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(key, rows)) {
      throw Exception('Could not save favorites on this device');
    }
  }

  Future<void> _mutate(void Function() optimistic,
      Future<void> Function(String? token, int version) persist) async {
    if (saving || loading) {
      throw StateError('Favorites are busy. Try again shortly.');
    }
    final before = List<PathRoute>.of(_favorites);
    final version = ++_version;
    final token = _token;
    final key = _storageKey;
    saving = true;
    error = null;
    optimistic();
    notifyListeners();
    try {
      await persist(token, version);
      if (!_disposed && version == _version) await _persistFavorites(key);
    } catch (e) {
      if (!_disposed && version == _version) {
        _favorites = before;
        error = e.toString();
      }
      rethrow;
    } finally {
      if (!_disposed && version == _version) {
        saving = false;
        notifyListeners();
      }
    }
  }

  Future<void> toggleFavorite(PathRoute route) async {
    final saved = _favorites.where((r) => _matches(r, route)).firstOrNull;
    if (saved != null) return removeFavorite(saved.id);
    if (route.coordinates.length < 2) {
      throw ArgumentError('Route geometry is unavailable');
    }
    await _mutate(() => _favorites.insert(0, route), (token, version) async {
      if (token == null) return;
      final data = await _request('POST', '/routes', token, route.toJson());
      if (!_disposed && version == _version) {
        _favorites[0] =
            PathRoute.fromJson(data['route'] as Map<String, dynamic>);
      }
    });
  }

  Future<void> removeFavorite(String id) =>
      _mutate(() => _favorites.removeWhere((r) => r.id == id),
          (token, _) async {
        if (token == null) return;
        await _request('DELETE', '/routes/${Uri.encodeComponent(id)}', token);
      });

  Future<void> renameFavorite(String id, String newName) async {
    final name = newName.trim();
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError('Use a name of 1-120 characters');
    }
    await _mutate(() {
      _favorites = _favorites
          .map((r) => r.id == id
              ? PathRoute.fromJson({...r.toJson(), 'name': name})
              : r)
          .toList();
    }, (token, _) async {
      if (token == null) return;
      await _request(
          'PATCH', '/routes/${Uri.encodeComponent(id)}', token, {'name': name});
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    auth.removeListener(_authChanged);
    _client.close();
    super.dispose();
  }
}
