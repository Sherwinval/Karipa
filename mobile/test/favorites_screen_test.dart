import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:karipa/screens/favorites_screen.dart';
import 'package:karipa/screens/recommended_routes_screen.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/favorite_routes_provider.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/widgets/route_map_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'favorite_routes_provider_test.dart' show route;

void main() {
  late BuiltInMapCachingProvider cache;
  setUpAll(() {
    cache = BuiltInMapCachingProvider.getOrCreateInstance(
        cacheDirectory: Directory('build/favorites-test-cache').absolute.path,
        maxCacheSize: null,
        readOnly: true);
  });
  tearDownAll(() => cache.destroy());

  Future<FavoriteRoutesProvider> pump(WidgetTester tester,
      {bool populated = false,
      bool imperial = false,
      double scale = 1,
      Size size = const Size(390, 844),
      Brightness brightness = Brightness.light,
      List<PathRoute>? saved,
      bool authenticated = false,
      http.Client? client,
      bool waitForLoad = true,
      Widget? home}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    SharedPreferences.setMockInitialValues({
      FavoriteRoutesProvider.storageKey:
          (saved ?? (populated ? [route()] : <PathRoute>[]))
              .map((r) => jsonEncode(r.toJson()))
              .toList(),
      if (imperial) 'unitSystem': 'imperial',
      if (authenticated) ...{'token': 'test-token', 'userId': '7'},
    });
    final auth = AuthService();
    await auth.initialized;
    final favorites = FavoriteRoutesProvider(auth, client: client);
    final units = UnitPreferences();
    await units.initialized;
    if (waitForLoad) await favorites.loadFavorites();
    addTearDown(() {
      favorites.dispose();
      units.dispose();
      auth.dispose();
    });
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: favorites),
          ChangeNotifierProvider.value(value: units),
        ],
        child: MaterialApp(
          theme: AppTheme.buildTheme(
              brightness: brightness, useGoogleFonts: false),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true),
              child: child!),
          home: home ?? const FavoritesScreen(),
          onGenerateRoute: (settings) => MaterialPageRoute(
              settings: settings,
              builder: (_) => Scaffold(body: Text(settings.name!))),
        )));
    if (waitForLoad) await tester.pumpAndSettle();
    return favorites;
  }

  testWidgets('empty state offers route planning', (tester) async {
    await pump(tester);
    expect(find.text('Saved routes'), findsOneWidget);
    expect(find.text('No saved routes yet.'), findsOneWidget);
    expect(find.text('Tap the heart on a planned route to save it for later.'),
        findsOneWidget);
    await tester.tap(find.byTooltip('Choose an activity to plan a route'));
    await tester.pumpAndSettle();
    expect(find.text('/activity_selection'), findsOneWidget);
    Navigator.pop(tester.element(find.text('/activity_selection')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Plan a route'));
    await tester.pumpAndSettle();
    expect(find.text('/activity_selection'), findsOneWidget);
  });

  testWidgets(
      'lists geometry, unit preference, preview and starts the saved route',
      (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      await pump(tester, populated: true, imperial: true);
      expect(find.text('Park loop'), findsOneWidget);
      expect(find.textContaining('1.55 mi'), findsOneWidget);
      expect(find.text('Walking'), findsOneWidget);
      expect(find.text('1.55 mi · Est. 30 min'), findsOneWidget);
      expect(find.byType(Chip), findsNothing);
      final map = tester.widget<RouteMapWidget>(find.byType(RouteMapWidget));
      expect(map.routePoints.length, 2);
      expect(map.interactive, isFalse);
      expect(tester.getSize(find.byType(RouteMapWidget)).height, 140);
      await tester.ensureVisible(find.text('View route'));
      await tester.tap(find.text('View route'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Start This Route'));
      await tester.tap(find.text('Start This Route'));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('/ready_to_start'));
      final args =
          ModalRoute.of(context)!.settings.arguments! as Map<String, dynamic>;
      expect(args['activity'], 'walking');
      expect(args['route'].coordinates.length, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });

  testWidgets('remove heart persists and shows confirmation', (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      final favorites = await pump(tester, populated: true);
      await tester.tap(find.byTooltip('Remove Park loop from saved routes'));
      await tester.pumpAndSettle();
      expect(favorites.favorites, hasLength(1));
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('‘Park loop’ will be removed from your saved routes.'),
          findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(favorites.favorites, isEmpty);
      expect(find.text('Route removed from saved routes'), findsOneWidget);
      expect(find.text('No saved routes yet.'), findsOneWidget);
      expect(
          (await SharedPreferences.getInstance())
              .getStringList(FavoriteRoutesProvider.storageKey),
          isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });

  testWidgets('empty state fits narrow screen with enlarged text',
      (tester) async {
    await pump(tester, scale: 2, size: const Size(320, 640));
    await tester.ensureVisible(find.text('Plan a route'));
    expect(tester.takeException(), isNull);
  });

  PathRoute legacy([String name = 'Park loop', String id = '42']) =>
      PathRoute.fromJson({'id': id, 'name': name, 'activityType': 'jogging'});

  testWidgets(
      'recommendation saving retains the existing toggle without confirmation',
      (tester) async {
    final tile = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
    await http.runWithClient(() async {
      final favorites = await pump(tester,
          home: RecommendedRoutesScreen(
              routes: [route()], activity: 'walking', targetDistanceKm: 2.5));
      await tester.ensureVisible(find.byTooltip('Save route'));
      await tester.tap(find.byTooltip('Save route'));
      await tester.pumpAndSettle();
      expect(favorites.isFavorite(route()), isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Route saved'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((_) async => http.Response.bytes(tile, 200,
            headers: {'content-type': 'image/png'})));
  });
  Finder heart(String name) => find.byTooltip('Remove $name from saved routes');
  for (final resolvedName in [null, 'Near F. Platon Street Loop A']) {
    testWidgets(
        '${resolvedName ?? 'generated fallback name'} survives saving and favorites reload',
        (tester) async {
      final tile = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aEOQAAAAASUVORK5CYII=');
      await http.runWithClient(() async {
        final original = PathRoute.fromJson({
          ...route().toJson(),
          'name': resolvedName ?? 'Loop route',
          'rank': 2,
          'isTopRecommendation': false
        });
        final favorites = await pump(tester,
            home: RecommendedRoutesScreen(
                routes: [original],
                activity: 'walking',
                targetDistanceKm: 2.5));
        final displayName = resolvedName ?? 'Loop Route 2';
        expect(find.text(displayName), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Save route'));
        await tester.tap(find.byTooltip('Save route'));
        await tester.pumpAndSettle();
        await favorites.loadFavorites();
        await tester.pumpAndSettle();
        expect(favorites.favorites.single.name, original.name);
        expect(favorites.favorites.single.id, original.id);
        expect(favorites.favorites.single.coordinates, original.coordinates);
        final context = tester.element(find.text('Recommended Routes'));
        Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const FavoritesScreen()));
        await tester.pumpAndSettle();
        expect(find.text(displayName), findsOneWidget);
        expect(find.byTooltip('Remove $displayName from saved routes'),
            findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
          () => MockClient((_) async => http.Response.bytes(tile, 200,
              headers: {'content-type': 'image/png'})));
    });
  }
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final dismissal in ['Keep route', 'Back', 'barrier']) {
    testWidgets(
        '$dismissal preserves saved state and prevents duplicate dialogs',
        (tester) async {
      final favorites = await pump(tester, saved: [legacy()]);
      final original = (await SharedPreferences.getInstance())
          .getStringList(FavoriteRoutesProvider.storageKey);
      await tester.tap(heart('Park loop'));
      await tester.tap(heart('Park loop'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Remove this saved route?'), findsOneWidget);
      expect(favorites.favorites, hasLength(1));
      if (dismissal == 'Keep route') {
        await tester.tap(find.text('Keep route'));
      } else if (dismissal == 'Back') {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tapAt(const Offset(4, 200));
      }
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(favorites.isFavorite(legacy()), isTrue);
      expect(
          (await SharedPreferences.getInstance())
              .getStringList(FavoriteRoutesProvider.storageKey),
          original);
      expect(find.text('Route removed from saved routes'), findsNothing);
    });
  }

  for (final fail in [false, true]) {
    testWidgets(
        'account removal waits, blocks duplicates and ${fail ? 'restores on failure' : 'confirms success'}',
        (tester) async {
      var response = Completer<http.Response>();
      var deletes = 0;
      final calls = <http.Request>[];
      final client = MockClient((request) async {
        calls.add(request);
        if (request.method == 'GET') {
          return http.Response(
              jsonEncode({
                'success': true,
                'routes': [legacy().toJson()]
              }),
              200);
        }
        deletes++;
        return response.future;
      });
      final favorites = await pump(tester, authenticated: true, client: client);
      await tap(tester, heart('Park loop'));
      expect(deletes, 0);
      final remove = tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Remove'))
          .onPressed!;
      remove();
      remove();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(deletes, 1);
      expect(calls.last.method, 'DELETE');
      expect(calls.last.url.path, '/api/routes/42');
      expect(calls.last.headers['Authorization'], 'Bearer test-token');
      expect(find.text('Removing…'), findsOneWidget);
      // Keep the card visible until persistence succeeds, even though the
      // existing provider has already applied its optimistic update.
      expect(find.text('Park loop'), findsOneWidget);
      expect(find.text('No saved routes yet.'), findsNothing);
      expect(find.text('Route removed from saved routes'), findsNothing);
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, 'Keep route'))
              .onPressed,
          isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tapAt(const Offset(4, 200));
      await tester.pump();
      expect(find.byType(AlertDialog), findsOneWidget);
      response.complete(
          http.Response(jsonEncode({'success': !fail}), fail ? 500 : 200));
      await tester.pumpAndSettle();
      if (fail) {
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(favorites.favorites.single.id, '42');
        expect(find.text('Could not update saved routes. Please try again.'),
            findsOneWidget);
        expect(find.text('Route removed from saved routes'), findsNothing);
        expect(find.text('Park loop'), findsOneWidget);
        response = Completer<http.Response>();
        await tester.tap(find.text('Remove'));
        await tester.pump();
        expect(deletes, 2);
        expect(find.text('Park loop'), findsOneWidget);
        response.complete(http.Response('{"success":true}', 200));
        await tester.pumpAndSettle();
        expect(favorites.favorites, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('No saved routes yet.'), findsOneWidget);
      } else {
        expect(find.byType(AlertDialog), findsNothing);
        expect(favorites.favorites, isEmpty);
        expect(find.text('Route removed from saved routes'), findsOneWidget);
        expect(find.text('No saved routes yet.'), findsOneWidget);
      }
    });
  }

  testWidgets('overflow Rename preserves the existing dialog and saving',
      (tester) async {
    final favorites = await pump(tester, saved: [legacy()]);
    await tap(tester, find.byTooltip('Options for Park loop'));
    await tap(tester, find.text('Rename route'));
    await tester.enterText(find.byType(TextFormField), 'Morning walk');
    await tap(tester, find.text('Save'));
    expect(favorites.favorites.single.name, 'Morning walk');
    expect(find.text('Route renamed'), findsOneWidget);
    await tap(tester, find.byTooltip('Options for Morning walk'));
    await tap(tester, find.text('Rename route'));
    await tester.enterText(find.byType(TextFormField), '');
    ScaffoldMessenger.of(tester.element(find.byType(FavoritesScreen)))
        .removeCurrentSnackBar();
    await tap(tester, find.text('Save'));
    expect(favorites.favorites.single.name, 'Morning walk');
    expect(find.textContaining('Could not rename route.'), findsOneWidget);
  });

  testWidgets('loading, failure, Retry and refresh retain provider behavior',
      (tester) async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      if (!response.isCompleted) return response.future;
      return http.Response(
          jsonEncode({
            'success': true,
            'routes': [legacy().toJson()]
          }),
          200);
    });
    final favorites = await pump(tester,
        authenticated: true, client: client, waitForLoad: false);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    response.complete(http.Response('{"success":false}', 503));
    await tester.pumpAndSettle();
    expect(
        find.text('Could not load or update saved routes. Please try again.'),
        findsOneWidget);
    await tap(tester, find.text('Retry'));
    expect(favorites.favorites, hasLength(1));
    final before = requests;
    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(requests, greaterThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'legacy routes preserve missing metrics and generated-name fallback',
      (tester) async {
    await pump(tester, saved: [
      PathRoute.fromJson({'id': 'legacy'})
    ]);
    expect(find.text('Route 1'), findsOneWidget);
    expect(find.text('Distance unavailable · Time estimate unavailable'),
        findsOneWidget);
    expect(find.text('Map preview unavailable'), findsOneWidget);
    await tap(tester, heart('Route 1'));
    expect(find.text('‘Route 1’ will be removed from your saved routes.'),
        findsOneWidget);
    await tap(tester, find.text('Keep route'));
    await tap(tester, find.text('View route'));
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Start This Route'))
            .onPressed,
        isNull);
  });

  testWidgets('removing a middle saved route retains the list scroll offset',
      (tester) async {
    await pump(tester,
        saved: List.generate(10, (i) => legacy('Route $i', '$i')));
    await tester.scrollUntilVisible(heart('Route 4'), 200);
    await tester.pumpAndSettle();
    final scroll =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final offset = scroll.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(heart('Route 4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(scroll.pixels, closeTo(offset, 1));
    expect(heart('Route 4'), findsNothing);
  });

  for (final size in [
    const Size(320, 480),
    const Size(360, 640),
    const Size(390, 844),
    const Size(430, 844),
    const Size(740, 320)
  ]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets(
            'balanced empty saved routes at $size text $scale ${brightness.name}',
            (tester) async {
          await pump(tester, size: size, scale: scale, brightness: brightness);
          final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          final appBar = tester.widget<AppBar>(find.byType(AppBar));
          expect(appBar.backgroundColor, scaffold.backgroundColor);
          expect(appBar.surfaceTintColor, scaffold.backgroundColor);
          final message = find
              .text('Tap the heart on a planned route to save it for later.');
          expect(tester.getSize(message).width, lessThanOrEqualTo(320));
          if (scale == 1 && size.height >= 640) {
            final safeBody = tester.getRect(find.byType(LayoutBuilder).first);
            final group = tester.getRect(find
                .ancestor(of: message, matching: find.byType(Column))
                .first);
            expect(group.center.dy, closeTo(safeBody.center.dy, 1));
          }
          await tester.ensureVisible(find.text('Plan a route'));
          await tester.pumpAndSettle();
          expect(find.text('Plan a route').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Plan a route'));
          await tester.pumpAndSettle();
          expect(find.text('/activity_selection'), findsOneWidget);
        });
        testWidgets(
            'long saved name and confirmation at $size text $scale ${brightness.name}',
            (tester) async {
          final name = List.filled(8, 'Riverside trail').join(' ');
          await pump(tester,
              size: size,
              scale: scale,
              brightness: brightness,
              saved: [legacy(name)]);
          expect(tester.takeException(), isNull);
          await tap(tester, heart(name));
          expect(find.text('‘$name’ will be removed from your saved routes.'),
              findsOneWidget);
          for (final label in ['Keep route', 'Remove']) {
            final action = find.text(label);
            expect(action.hitTestable(), findsOneWidget);
            final button = find
                .ancestor(
                    of: action, matching: find.bySubtype<ButtonStyleButton>())
                .first;
            expect(
                tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
            expect(tester.getRect(button).bottom,
                lessThanOrEqualTo(size.height - 24));
          }
          await tester.tap(find.text('Keep route'));
          await tester.pumpAndSettle();
          await tap(tester, find.text('View route'));
          expect(tester.takeException(), isNull);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          await tap(tester, find.byTooltip('Options for $name'));
          expect(find.text('Rename route'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
