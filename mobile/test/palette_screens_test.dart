import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:karipa/theme/app_theme.dart';
import 'package:karipa/theme/design_tokens.dart';
import 'package:karipa/services/auth_service.dart';
import 'package:karipa/services/theme_service.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/screens/home_screen.dart';
import 'package:karipa/screens/main_navigation_shell.dart';
import 'package:karipa/screens/login_screen.dart';
import 'package:karipa/screens/register_screen.dart';
import 'package:karipa/screens/otp_screen.dart';
import 'package:karipa/screens/profile_screen.dart';
import 'package:karipa/screens/activity_selection_screen.dart';
import 'package:karipa/screens/activity_history_screen.dart';
import 'package:karipa/screens/activity_setup_screen.dart';
import 'package:karipa/screens/route_planning_screen.dart';
import 'package:karipa/screens/ready_to_start_screen.dart';
import 'package:karipa/screens/recommended_routes_screen.dart';
import 'package:karipa/screens/activity_complete_screen.dart';
import 'package:karipa/widgets/karipa_logo.dart';
import 'package:karipa/widgets/activity_selection_card.dart';

void main() {
  const captureGlass = bool.fromEnvironment('GLASS_CAPTURE');
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    var sdk = File(Platform.resolvedExecutable).parent;
    while (sdk.parent.path != sdk.path) {
      final icons = File(
          '${sdk.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        await (FontLoader('MaterialIcons')
              ..addFont(
                  Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
            .load();
        break;
      }
      sdk = sdk.parent;
    }
    // Optional local fonts make review PNGs readable without network access.
    // Production continues to use its unchanged Manrope/Inter configuration.
    for (final pair in [('Manrope', 'arialbd.ttf'), ('Inter', 'arial.ttf')]) {
      final file = File('C:/Windows/Fonts/${pair.$2}');
      if (file.existsSync()) {
        final loader = FontLoader(pair.$1)
          ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
        await loader.load();
      }
    }
  });
  final route = PathRoute.fromJson({
    'id': 'palette-review',
    'name': 'Review route',
    'activityType': 'walking',
    'distanceKm': 5.0,
    'durationSeconds': 3600,
  });
  final screens = <String, Widget>{
    if (captureGlass) ...{
      'tab-home': const MainNavigationShell(),
      'tab-leaderboard': const MainNavigationShell(initialIndex: 1),
      'tab-history': const MainNavigationShell(initialIndex: 2),
      'tab-profile': const MainNavigationShell(initialIndex: 3),
    },
    'home': const HomeScreen(),
    'login': const LoginScreen(),
    'register': const RegisterScreen(),
    'otp': const OtpScreen(email: 'review@example.com'),
    'profile': const ProfileScreen(),
    'exit-dialog': const ProfileScreen(),
    'selection': const ActivitySelectionScreen(),
    'history-empty': const ActivityHistoryScreen(),
    'setup': const ActivitySetupScreen(activityType: 'walking'),
    'planning': const RoutePlanningScreen(activity: 'walking'),
    'ready': ReadyToStartScreen(route: route, activity: 'walking'),
    'recommendations-empty': const RecommendedRoutesScreen(
        routes: [], activity: 'walking', targetDistanceKm: 5),
    'recommendations': RecommendedRoutesScreen(
        routes: [route], activity: 'walking', targetDistanceKm: 5),
    'complete': ActivityCompleteScreen(
        activityType: 'walking',
        distanceKm: 5,
        durationSeconds: 3600,
        paceOrSpeed: '12:00',
        calories: 200,
        route: route,
        gpsPoints: const []),
  };
  test('approved light and dark role mappings reach themed components', () {
    final t = AppTheme.buildTheme(useGoogleFonts: false);
    expect(t.scaffoldBackgroundColor, KaripaPalette.merino);
    expect(t.appBarTheme.backgroundColor, KaripaPalette.merino);
    expect(t.cardTheme.color, KaripaPalette.warmIvory);
    expect(t.inputDecorationTheme.fillColor, KaripaPalette.warmIvory);
    expect(t.dialogTheme.backgroundColor, KaripaPalette.warmIvory);
    expect(t.bottomNavigationBarTheme.backgroundColor, KaripaPalette.merino);
    expect(t.drawerTheme.backgroundColor, KaripaPalette.merino);
    expect(t.navigationRailTheme.backgroundColor, KaripaPalette.merino);
    expect(t.navigationBarTheme.indicatorColor, KaripaPalette.paleBlue);
    expect(t.chipTheme.selectedColor, KaripaPalette.paleBlue);
    expect(t.colorScheme.onTertiaryContainer, KaripaPalette.veniceBlue);
    expect(t.colorScheme.primary, KaripaPalette.veniceBlue);
    expect(t.colorScheme.onPrimary, KaripaPalette.merino);
    expect(t.colorScheme.primaryContainer, KaripaPalette.paleBlue);

    final dark =
        AppTheme.buildTheme(brightness: Brightness.dark, useGoogleFonts: false);
    expect(dark.scaffoldBackgroundColor, KaripaPalette.darkBackground);
    expect(dark.cardTheme.color, KaripaPalette.ink);
    expect(dark.colorScheme.primaryContainer, KaripaPalette.darkFeature);
    expect(dark.colorScheme.primary, KaripaPalette.rockBlue);
    expect(dark.colorScheme.onPrimary, KaripaPalette.ink);
    expect(dark.colorScheme.onTertiaryContainer, KaripaPalette.paleBlue);
    expect(dark.textTheme.titleMedium?.color, KaripaPalette.paleBlue);
  });
  for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0), (1280.0, 1.0)]) {
    for (final brightness in Brightness.values) {
      for (final entry in screens.entries) {
        if (scale == 2 &&
            !['home', 'login', 'planning'].contains(entry.key) &&
            !entry.key.startsWith('tab-')) {
          continue;
        }
        if (width == 1280 && entry.key.startsWith('tab-')) continue;
        final variant = '${entry.key} $width ${brightness.name}';
        testWidgets(scale == 1 ? variant : '$variant at ${scale * 100}% text',
            (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 900);
          if (entry.key.startsWith('tab-')) {
            tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
            tester.view.viewPadding =
                const FakeViewPadding(top: 24, bottom: 24);
            addTearDown(tester.view.resetPadding);
            addTearDown(tester.view.resetViewPadding);
          }
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          SharedPreferences.setMockInitialValues({'isGuest': true});
          final boundary = GlobalKey();
          await tester.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthService()),
              ChangeNotifierProvider(
                  create: (_) => ThemeService()
                    ..toggleTheme(brightness == Brightness.dark)),
              ChangeNotifierProvider(create: (_) => UnitPreferences()),
            ],
            child: RepaintBoundary(
                key: boundary,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.buildTheme(
                      brightness: brightness, useGoogleFonts: false),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: child!,
                  ),
                  home: entry.value,
                )),
          ));
          await tester.pumpAndSettle();
          if (entry.key == 'exit-dialog') {
            await tester.scrollUntilVisible(
              find.text('Exit Guest Mode'),
              400,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.tap(find.text('Exit Guest Mode'));
            await tester.pumpAndSettle();
            expect(find.byType(AlertDialog), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          if (entry.key == 'ready') {
            expect(find.text('No GPS position from planning'), findsOneWidget);
          }
          if (entry.key == 'profile' || entry.key == 'tab-profile') {
            final accountStatus =
                tester.getTopLeft(find.text('Account status'));
            expect(tester.getTopLeft(find.text('Activity History')).dx,
                accountStatus.dx);
          }
          if (entry.key == 'selection') {
            final card = find.byWidgetPredicate(
                (widget) => widget is ActivitySelectionCard && widget.selected);
            final scheme = Theme.of(tester.element(card)).colorScheme;
            final surface = tester.widget<AnimatedContainer>(find.descendant(
                of: card, matching: find.byType(AnimatedContainer)));
            final indicator = find.descendant(
                of: card, matching: find.byType(ActivitySelectionIndicator));
            final check = tester.widget<Icon>(find.descendant(
                of: indicator, matching: find.byIcon(Icons.check)));
            final accent = KaripaGreenAccent.secondaryChoice(
                scheme.surfaceContainerLow, brightness);
            expect((surface.decoration as BoxDecoration).border!.top.color,
                scheme.primary);
            expect(check.color, accent.foreground);
          }
          if (entry.key == 'planning') {
            final selected = find.byWidgetPredicate(
                (widget) => widget is ChoiceChip && widget.selected);
            final label =
                find.descendant(of: selected, matching: find.byType(Text));
            final context = tester.element(label);
            final scheme = Theme.of(context).colorScheme;
            final accent = KaripaGreenAccent.secondaryChoice(
                scheme.surfaceContainerLow, brightness);
            final chip = tester.widget<ChoiceChip>(selected);
            expect(DefaultTextStyle.of(context).style.color, accent.foreground);
            expect(chip.selectedColor, accent.surface);
            expect(chip.checkmarkColor, accent.foreground);
            expect(chip.showCheckmark, isTrue);
            final luminance = [
              accent.surface.computeLuminance(),
              accent.foreground.computeLuminance()
            ]..sort();
            expect((luminance.last + 0.05) / (luminance.first + 0.05),
                greaterThanOrEqualTo(4.5));
          }
          for (final element in find.byType(ElevatedButton).evaluate()) {
            final button = element.widget as ElevatedButton;
            final themeStyle = Theme.of(element).elevatedButtonTheme.style!;
            final style = button.style?.merge(themeStyle) ?? themeStyle;
            final states =
                button.enabled ? <WidgetState>{} : {WidgetState.disabled};
            final fill = style.backgroundColor!.resolve(states)!;
            final ink = style.foregroundColor!.resolve(states)!;
            final values = [fill.computeLuminance(), ink.computeLuminance()]
              ..sort();
            expect((values.last + 0.05) / (values.first + 0.05),
                greaterThanOrEqualTo(4.5));
          }
          if (captureGlass || const bool.fromEnvironment('PALETTE_CAPTURE')) {
            if (captureGlass && entry.key == 'tab-profile') {
              await tester.drag(find.byType(SingleChildScrollView).first,
                  const Offset(0, -96));
              await tester.pumpAndSettle();
            }
            if (entry.key == 'home' ||
                entry.key == 'tab-home' ||
                entry.key == 'login' ||
                entry.key == 'register') {
              await tester.runAsync(() async {
                final context = boundary.currentContext!;
                for (final asset in [
                  KaripaLogo.symbolAsset,
                  brightness == Brightness.light
                      ? KaripaLogo.lightWordmarkAsset
                      : KaripaLogo.darkWordmarkAsset,
                ]) {
                  await precacheImage(AssetImage(asset), context);
                }
              });
              await tester.pump();
            }
            await tester.runAsync(() async {
              final render = boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final image = await render.toImage();
              final bytes =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              final directory = Directory(captureGlass
                  ? 'build/header-glass-review'
                  : 'build/approved-palette-review')
                ..createSync(recursive: true);
              File('${directory.path}/${entry.key}-${width.toInt()}-${brightness.name}.png')
                  .writeAsBytesSync(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
        });
      }
    }
  }
}
