import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class WorkoutGpsFixture {
  WorkoutGpsFixture(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_location, (call) async {
      return switch (call.method) {
        'isLocationServiceEnabled' => true,
        'checkPermission' => 2,
        _ => null,
      };
    });
    messenger.setMockStreamHandler(
      _positions,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          starts++;
          _sink = sink;
        },
        onCancel: (_) => stops++,
      ),
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(_location, null);
      messenger.setMockStreamHandler(_positions, null);
    });
  }

  static const _location = MethodChannel('flutter.baseflow.com/geolocator');
  static const _positions =
      EventChannel('flutter.baseflow.com/geolocator_updates');
  late MockStreamHandlerEventSink _sink;
  int starts = 0;
  int stops = 0;

  void fix(int step, {int secondsAgo = 8}) => _sink.success({
        'latitude': 14.5995 + step * 0.0001,
        'longitude': 120.9802,
        'accuracy': 5.0,
        'timestamp': DateTime.now()
            .subtract(Duration(seconds: secondsAgo - step))
            .millisecondsSinceEpoch,
      });
}
