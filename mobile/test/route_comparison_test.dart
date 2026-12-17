import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/screens/recommended_routes_screen.dart';
import 'package:karipa/screens/route_details_screen.dart';
import 'package:karipa/services/api_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/routes/route_comparison_banner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const insight = 'Route B applies hill avoidance; Route A is closer to 5 km.';
const reason =
    'B trades a small distance difference for applied hill avoidance.';

Map<String, dynamic> routeJson() => {
      'id': 'b',
      'name': 'Route B',
      'activityType': 'running',
      'distanceKm': 5.02,
      'targetDistanceKm': 5,
      'durationSeconds': 1800,
      'rankingSource': 'groq',
      'isTopRecommendation': true,
      'rank': 1,
      'reasoning': reason,
      'overallInsight': insight,
      'features': {'isLoop': true},
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('parses and preserves Groq comparison metadata when saving a route', () {
    final route = PathRoute.fromJson(routeJson());
    expect(route.usesAiComparison, isTrue);
    final restored = PathRoute.fromJson(route.toJson());
    expect(restored.overallInsight, insight);
    expect(restored.reasoning, reason);
    expect(restored.rankingSource, 'groq');
    expect(restored.isTopRecommendation, isTrue);
    expect(restored.rank, 1);
  });

  test('continues parsing stored legacy AI comparisons', () {
    final json = routeJson()..remove('overallInsight');
    json['comparisonInsight'] = insight;
    json['rankingSource'] = 'ai_assisted';
    final route = PathRoute.fromJson(json);
    expect(route.overallInsight, insight);
    expect(route.usesAiComparison, isTrue);
  });

  testWidgets('corridor request keeps the planning pin and presents coverage and distance hints', (tester) async {
    late List<PathRoute> routes;
    await http.runWithClient(() async {
      routes = await ApiService.generateRoutes(activity:'running',targetDistanceKm:5,
        preferences:{},latitude:14.25,longitude:121.1,corridorId:'public');
    }, () => MockClient((request) async {
      final body=jsonDecode(request.body);
      expect(body['corridorId'],'public');
      expect(body['startLocation'],{'latitude':14.25,'longitude':121.1});
      return http.Response(jsonEncode({'success':true,'routes':[
        {...routeJson(),'viaPopularCorridor':true,'corridorCoveragePercent':82}
      ],'meta':{'corridorNotice':'Increase distance for a longer stretch','suggestedMinDistanceKm':8}}),200);
    }));
    await pumpScreen(tester,RecommendedRoutesScreen(routes:routes,activity:'running',targetDistanceKm:5));
    expect(find.text('Increase distance for a longer stretch'),findsOneWidget);
    expect(find.text('Use 8.0 km'),findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('82% coverage'),100);
    expect(find.textContaining('Via Popular Corridor'),findsOneWidget);
  });

  test('reads summary/source from API meta and does not dismiss compared notes',
      () async {
    final json = routeJson()
      ..remove('overallInsight')
      ..remove('rankingSource');
    await http.runWithClient(() async {
      final routes = await ApiService.generateRoutes(
        activity: 'running',
        targetDistanceKm: 5,
        preferences: {'preferLoop': true},
        latitude: 0,
        longitude: 0,
        additionalNotes: 'flat recovery run',
      );
      expect(routes.single.overallInsight, insight);
      expect(routes.single.rankingSource, 'groq');
      expect(routes.single.preferenceNotice, isNull);
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({
              'success': true,
              'routes': [json],
              'meta': {
                'overallInsight': insight,
                'rankingSource': 'groq',
                'notesInterpreted': false,
              },
            }),
            200)));
  });

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('comparison list at width $width and text scale $scale',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await pumpScreen(
            tester,
            RecommendedRoutesScreen(
              routes: [PathRoute.fromJson(routeJson())],
              activity: 'running',
              targetDistanceKm: 5,
            ),
            scale: scale);
        expect(find.byType(RouteComparisonBanner), findsOneWidget);
        expect(find.text(insight), findsNothing);
        await tester.scrollUntilVisible(find.text('Recommended'), 150);
        expect(find.text('Recommended'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('View route'), 120);
        expect(find.text(reason), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('details show only selected route facts and recommendation',
      (tester) async {
    await pumpScreen(
        tester,
        RouteDetailsScreen(
          route: PathRoute.fromJson(routeJson()),
          activity: 'running',
        ));
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.byType(RouteComparisonBanner), findsNothing);
    expect(find.text(insight), findsNothing);
    expect(find.text('AI comparison: $reason'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fallback route is not labeled as an AI comparison',
      (tester) async {
    final json = routeJson()
      ..remove('overallInsight')
      ..['rankingSource'] = 'deterministic_fallback';
    await pumpScreen(
        tester,
        RouteDetailsScreen(
          route: PathRoute.fromJson(json),
          activity: 'running',
        ));
    expect(find.text('Fallback ranking'), findsNothing);
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('#1 Recommended'), findsNothing);
    expect(find.byType(RouteComparisonBanner), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> pumpScreen(WidgetTester tester, Widget screen,
    {double scale = 1}) async {
  await tester.pumpWidget(ChangeNotifierProvider(
    create: (_) => UnitPreferences(),
    child: MaterialApp(
      theme: AppTheme.buildTheme(useGoogleFonts: false),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pumpAndSettle();
}
