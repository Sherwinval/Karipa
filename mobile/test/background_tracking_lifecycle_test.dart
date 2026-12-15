import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/screens/active_tracking_screen.dart';
import 'package:karipa/services/active_recording_draft_store.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'workout_gps_fixture.dart';

void main() {
  testWidgets('background GPS and active time continue until manual Pause',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final gps = WorkoutGpsFixture(tester);
    final store = ActiveRecordingDraftStore('guest');
    var now = DateTime.now().toUtc();
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => UnitPreferences(),
      child: MaterialApp(
        theme: AppTheme.buildTheme(
            brightness: Brightness.light, useGoogleFonts: false),
        home: ActiveTrackingScreen(
          activity: 'walking',
          recordingMode: 'free_recording',
          now: () => now,
        ),
      ),
    ));
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(gps.starts, 1);
    final state = tester.state(find.byType(ActiveTrackingScreen))
        as WidgetsBindingObserver;
    int pointCount() => tester
        .widget<RouteMapWidget>(find.byType(RouteMapWidget))
        .trackedPoints!
        .length;

    gps.fix(0);
    await tester.pump();
    state.didChangeAppLifecycleState(AppLifecycleState.inactive);
    state.didChangeAppLifecycleState(AppLifecycleState.hidden);
    state.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect((await store.load())!.points, hasLength(1));

    for (var step = 1; step <= 5; step++) {
      gps.fix(step);
    }
    now = now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect((await store.load())!.points, hasLength(6));
    expect(pointCount(), 6);
    expect(find.text('00:20', findRichText: true), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(gps.stops, 0);

    state.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    gps.fix(6);
    now = now.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(pointCount(), 6);
    expect(find.text('00:20', findRichText: true), findsOneWidget);
    expect((await store.load())!.isPaused, isTrue);
    await tester.tap(find.text('Resume'));
    await tester.pump();
    gps.fix(7);
    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(pointCount(), 7);
    expect(find.text('00:22', findRichText: true), findsOneWidget);
    expect(gps.starts, 1);

    await tester.pump(const Duration(seconds: 10));
    expect((await store.load())!.points, hasLength(7));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(gps.stops, 1);
  });
}
