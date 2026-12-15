import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DeviceConnectivity {
  static const _channel = MethodChannel('karipa/connectivity');
  static const _events = EventChannel('karipa/connectivity/events');
  static const offlineRouteMessage =
      "You're offline. Connect to generate new routes, or start a Saved Favorite or Free Recording.";

  @visibleForTesting
  static bool useNativeChannel =
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<bool> isOffline() async {
    if (!useNativeChannel) return false;
    try {
      return await _channel.invokeMethod<bool>('isOnline') == false;
    } on MissingPluginException {
      return false;
    }
  }

  static Stream<bool> get changes =>
      _events.receiveBroadcastStream().cast<bool>().distinct();
}
