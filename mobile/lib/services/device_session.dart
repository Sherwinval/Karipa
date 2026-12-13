import 'package:shared_preferences/shared_preferences.dart';

class DeviceSession {
  String? token;
  String? userId;
  String? email;
  String? name;
  bool isVerified = false;
  bool isGuest = false;
  final profile = <String, dynamic>{};

  static const _profileKeys = {
    'heightCm': 'height',
    'weightKg': 'weight',
    'photoData': 'profilePhoto',
  };

  static DeviceSession restore(SharedPreferences prefs) {
    final session = DeviceSession()
      ..token = prefs.getString('jwt_token') ?? prefs.getString('token')
      ..userId = prefs.getString('user_id') ?? prefs.getString('userId')
      ..name = prefs.getString('user_name') ?? prefs.getString('name')
      ..email = prefs.getString('user_email');
    final signedIn = session.token?.isNotEmpty == true;
    session.isVerified = prefs.getBool('is_verified') ?? signedIn;
    session.isGuest = !signedIn && (prefs.getBool('isGuest') ?? false);
    if (session.isGuest) session.name ??= 'Guest';
    if (signedIn) {
      for (final entry in _profileKeys.entries) {
        if (prefs.containsKey(entry.value)) {
          session.profile[entry.key] = prefs.get(entry.value);
        }
      }
    }
    return session;
  }

  void updateProfile(Map<dynamic, dynamic> values) {
    final updatedName = values['name'];
    if (updatedName is String && updatedName.trim().isNotEmpty) {
      name = updatedName;
    }
    for (final key in _profileKeys.keys) {
      if (values.containsKey(key)) profile[key] = values[key];
    }
  }

  Future<void> save(SharedPreferences prefs) async {
    final values = <String, Object?>{
      'jwt_token': token,
      'user_id': userId,
      'user_email': email,
      'user_name': name,
      'is_verified': token == null ? null : isVerified,
      'isGuest': isGuest,
      for (final entry in _profileKeys.entries)
        entry.value: profile[entry.key] as Object?,
      'token': null,
      'userId': null,
      'name': null,
    };
    await Future.wait(values.entries.map((entry) {
      final value = entry.value;
      return switch (value) {
        String() => prefs.setString(entry.key, value),
        bool() => prefs.setBool(entry.key, value),
        num() => prefs.setDouble(entry.key, value.toDouble()),
        _ => prefs.remove(entry.key),
      };
    }));
  }
}
