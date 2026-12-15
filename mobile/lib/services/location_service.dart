import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

enum LocationStatus {
  ready,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  lowAccuracy,
  error,
}

class RecordedPoint {
  final double latitude;
  final double longitude;
  final DateTime timestamp;
  final double accuracy;
  final double heading;
  final double headingAccuracy;
  final double speed;

  RecordedPoint({
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    required this.accuracy,
    this.heading = -1,
    this.headingAccuracy = -1,
    this.speed = -1,
  });

  factory RecordedPoint.fromPosition(Position position) => RecordedPoint(
        latitude: position.latitude,
        longitude: position.longitude,
        timestamp: position.timestamp,
        accuracy: position.accuracy,
        heading: position.heading,
        headingAccuracy: position.headingAccuracy,
        speed: position.speed,
      );

  factory RecordedPoint.fromJson(Map<String, dynamic> json) => RecordedPoint(
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        timestamp: DateTime.parse(json['timestamp'] as String),
        accuracy: (json['accuracy'] as num).toDouble(),
      );

  LatLng toLatLng() => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': timestamp.toIso8601String(),
        'accuracy': accuracy,
      };
}

class GpsSegmentDistance {
  static double acceptedMeters(RecordedPoint previous, RecordedPoint current) {
    final elapsed = current.timestamp.difference(previous.timestamp);
    if (elapsed <= Duration.zero || elapsed > const Duration(seconds: 30)) {
      return 0;
    }
    final meters = Geolocator.distanceBetween(
      previous.latitude,
      previous.longitude,
      current.latitude,
      current.longitude,
    );
    return meters >= 1.5 ? meters : 0;
  }
}

class LocationService {
  static Future<void> requestWorkoutNotifications() async {
    if (kIsWeb || !Platform.isAndroid) return;
    const channel = MethodChannel('karipa/workout');
    await channel.invokeMethod<void>('requestNotifications');
  }

  static Future<LocationStatus> checkPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationStatus.serviceDisabled;
    }
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      return LocationStatus.permissionDenied;
    }
    if (permission == LocationPermission.deniedForever) {
      return LocationStatus.permissionDeniedForever;
    }
    return LocationStatus.ready;
  }

  static Future<LocationStatus> checkAndRequestPermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationStatus.serviceDisabled;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return LocationStatus.permissionDenied;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return LocationStatus.permissionDeniedForever;
    }

    return LocationStatus.ready;
  }

  /// Obtains the current device location
  static Future<Position?> getCurrentPosition() async {
    final status = await checkAndRequestPermission();
    if (status != LocationStatus.ready) {
      return null;
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// Creates a filtered position stream for live activity tracking
  static Stream<RecordedPoint> getTrackingStream() {
    final locationSettings = !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 2,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Karipa',
              notificationText: 'Recording active workout',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 2,
          );

    Position? previousPos;

    return Geolocator.getPositionStream(locationSettings: locationSettings)
        .where((pos) {
      final now = DateTime.now();
      final age = now.difference(pos.timestamp);
      if (age.isNegative || age > const Duration(seconds: 15)) {
        return false;
      }
      // Report poor fixes without making them the reference for jump filtering.
      if (pos.accuracy > 30) return true;

      // Filter out unrealistic GPS teleport jumps
      if (previousPos != null) {
        final distance = Geolocator.distanceBetween(
          previousPos!.latitude,
          previousPos!.longitude,
          pos.latitude,
          pos.longitude,
        );
        final timeSeconds =
            (pos.timestamp.difference(previousPos!.timestamp).inMilliseconds) /
                1000.0;
        if (timeSeconds <= 0) return false;
        final speedMs = distance / timeSeconds;
        // Reject implausible jumps rather than treating them as traveled distance.
        if (speedMs > 35.0) return false;
      }

      previousPos = pos;
      return true;
    }).map(RecordedPoint.fromPosition);
  }
}
