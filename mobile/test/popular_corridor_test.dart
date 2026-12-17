import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/models/popular_corridor_model.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/widgets/map/popular_corridor_explorer.dart';

void main() {
  testWidgets('viewport retry, activity filter and private guest handoff',
      (tester) async {
    SharedPreferences.setMockInitialValues({'unitSystem': 'imperial'});
    final units = UnitPreferences();
    await units.initialized;
    var attempts = 0;
    String? chosen;
    final corridor = PopularCorridorModel.fromJson({
      'id': 'public',
      'title': 'Laguna stretch',
      'approximateLengthKm': 1.609344,
      'uniqueUserCount': 5,
      'activityTypes': ['running'],
      'coordinates': [
        [121.12, 14.24],
        [121.13, 14.25]
      ]
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: units,
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: PopularCorridorExplorer(
                        onSelect: (c) => chosen = c.id,
                        load: (bbox, type) async {
                          if (attempts++ == 0) throw Exception('offline');
                          return (
                            corridors: type == 'all'
                                ? <PopularCorridorModel>[]
                                : [corridor],
                            includesDemoData: true
                          );
                        }))))));
    Future<void> fetch() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    await tester.tap(find.text('Popular Near Me'));
    await fetch();
    await tester.tap(find.textContaining('Retry'));
    await fetch();
    expect(find.textContaining('Not enough community'), findsOneWidget);
    await tester.tap(find.text('Run'));
    await fetch();
    await tester.tap(find.text('Laguna stretch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Starts & ends are hidden'), findsOneWidget);
    expect(find.text('Sample community data'), findsOneWidget);
    expect(find.textContaining('1.00 mi'), findsOneWidget);
    await tester.tap(find.text('Route Through This Area'));
    await tester.pumpAndSettle();
    expect(chosen, 'public');
  });
  test('parses public geometry in GeoJSON order and accepts legacy routes', () {
    final corridor = PopularCorridorModel.fromJson({
      'coordinates': [
        [121, 14],
        [121.01, 14]
      ]
    });
    expect(corridor.coordinates.first.latitude, 14);
    expect(corridor.coordinates.first.longitude, 121);
    expect(PathRoute.fromJson({}).viaPopularCorridor, isFalse);
    final route = PathRoute.fromJson({
      'viaPopularCorridor': true,
      'corridorCoveragePercent': 85,
      'corridorId': 'shared'
    });
    expect(route.corridorCoveragePercent, 85);
    expect(route.toJson()['corridorId'], 'shared');
  });
  testWidgets(
      'guest planner offers corridor discovery without a session provider',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PopularCorridorExplorer(onSelect: (_) {}))));
    expect(find.widgetWithText(FilterChip, 'Popular Near Me'), findsOneWidget);
    expect(find.text('All'), findsNothing);
  });
}
