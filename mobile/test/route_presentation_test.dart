import 'package:flutter_test/flutter_test.dart';
import 'package:karipa/models/route_model.dart';
import 'package:karipa/screens/route_presentation.dart';
import 'package:karipa/services/unit_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

PathRoute fixture(
        {String id = 'route-a',
        String name = 'Loop route',
        int rank = 1,
        bool recommended = true,
        double distance = 5.35,
        Map<String, Object?> features = const {'isLoop': true},
        String? reasoning,
        String? overallInsight}) =>
    PathRoute.fromJson({
      'id': id,
      'name': name,
      'rank': rank,
      'isTopRecommendation': recommended,
      'rankingSource': 'groq',
      'targetDistanceKm': 5,
      'distanceKm': distance,
      'features': features,
      'reasoning': reasoning ?? '',
      'overallInsight': overallInsight,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('uses supported shape names and preserves meaningful existing names',
      () {
    expect(routeDisplayName(fixture()), 'Loop Route 1');
    expect(routeDisplayName(fixture(name: 'Preference-costed loop', rank: 2)),
        'Loop Route 2');
    expect(
        routeDisplayName(fixture(
            name: 'Exact-distance out-and-back', features: {'isLoop': false})),
        'Out-and-back Route 1');
    expect(routeDisplayName(fixture(name: 'Valhalla Route', features: {})),
        'Route 1');
    expect(routeDisplayName(fixture(name: 'Morning at the old market')),
        'Morning at the old market');
    expect(routeDisplayName(fixture(name: 'Tanauan Central Loop')),
        'Tanauan Central Loop');
    expect(routeDisplayName(fixture(name: 'Route 99')), 'Route 99');
  });

  test(
      'does not infer places or directions from arbitrary labels or coordinates',
      () {
    final route = PathRoute.fromJson({
      ...fixture().toJson(),
      'city': 'Unverified City',
      'street': 'Unverified Street',
      'features': {
        'isLoop': true,
        'roadTypes': ['Mabini Street']
      },
      'geometry': {
        'coordinates': [
          [121.148, 14.082],
          [121.15, 14.08]
        ]
      },
    });
    expect(routeDisplayName(route), 'Loop Route 1');
  });

  test('rank-based names survive serialization, rebuilds and saved-list order',
      () {
    final routes = [
      fixture(),
      fixture(id: 'route-b', rank: 2, recommended: false)
    ];
    final before = RoutePresentations(routes).items.map((p) => p.name).toList();
    final restored = routes.map((r) => PathRoute.fromJson(r.toJson())).toList();
    expect(RoutePresentations(restored).items.map((p) => p.name), before);
    expect(restored.reversed.map(routeDisplayName), before.reversed);
    expect(routes.first.id, 'route-a');
    expect(routes.first.name, 'Loop route');
    expect(
        restored.first.toJson()['geometry'], routes.first.toJson()['geometry']);
  });

  test('duplicate legacy labels are distinct without changing route identities',
      () {
    final routes = [fixture(), fixture(id: 'route-b', recommended: false)];
    final names = RoutePresentations(routes).items.map((p) => p.name).toList();
    expect(names.toSet(), hasLength(2));
    expect(RoutePresentations(routes).items.map((p) => p.name), names);
    expect(routes[1].name, 'Loop route');
  });

  test(
      'resolved location names survive serialization and recommendation changes',
      () {
    final routes = [
      fixture(name: 'Near F. Platon Street Loop B'),
      fixture(
          id: 'route-b',
          name: 'Near F. Platon Street Loop A',
          rank: 2,
          recommended: false),
    ];
    final restored =
        routes.map((route) => PathRoute.fromJson(route.toJson())).toList();
    expect(RoutePresentations(restored).items.map((item) => item.name),
        routes.map((route) => route.name));
    expect(restored.reversed.map(routeDisplayName),
        routes.reversed.map((route) => route.name));
  });

  test('a nearer alternative never replaces the authoritative recommendation',
      () {
    final winner = fixture(
        distance: 4.45,
        features: {'isLoop': true, 'isClosedLoop': true},
        overallInsight: 'The 5.35 km route is closest.',
        reasoning: 'Unsupported prose. ' * 100);
    final closer =
        fixture(id: 'closer', distance: 5.35, rank: 2, recommended: false);
    final presentation =
        RoutePresentations([winner, closer], targetDistanceKm: 5);
    expect(presentation.recommended!.route, same(winner));
    expect(presentation.recommended!.name, 'Loop Route 1');
    expect(presentation.recommended!.recommendationReason,
        isNot(contains('closest')));
    expect(presentation.recommended!.recommendationReason,
        contains('0.55 km short'));
    expect(presentation.items.last.isRecommended, isFalse);
    expect(presentation.items.last.insight, isNull);
    expect(presentation.items.map((p) => p.route), [winner, closer]);
  });

  test('unknown deciding factors get neutral copy rather than invented claims',
      () {
    final winner = fixture(
        distance: 4.45,
        features: {},
        reasoning: 'Safer, flatter and well-lit.');
    final alternative =
        fixture(id: 'closer', distance: 5.35, rank: 2, recommended: false);
    final result = RoutePresentations([winner, alternative]);
    expect(result.recommended!.recommendationReason,
        contains('preference advantage is not verified'));
    expect(
        result.recommended!.recommendationReason, isNot(contains('closest')));
    expect(result.recommended!.recommendationReason, isNot(contains('safer')));
  });

  test(
      'comparative loop insight requires measured repetition for every other loop',
      () {
    final winner = fixture(distance: 4.45, features: {
      'isLoop': true,
      'isClosedLoop': true,
      'backtrackingRatio': 0.01
    });
    final closer = fixture(
        id: 'closer',
        rank: 2,
        recommended: false,
        distance: 5.35,
        features: {
          'isLoop': true,
          'isClosedLoop': true,
          'backtrackingRatio': 0.2
        });
    final result = RoutePresentations([winner, closer]);
    expect(result.recommended!.insight, 'About 1% of this route repeats');
    expect(result.recommended!.recommendationReason, contains('0.55 km short'));
    expect(result.recommended!.recommendationReason!.split(' ').length,
        inInclusiveRange(18, 28));
    final unknown = fixture(
        id: 'unknown',
        rank: 3,
        recommended: false,
        features: {'isLoop': true, 'isClosedLoop': true});
    expect(
        RoutePresentations([winner, closer, unknown])
            .recommended!
            .recommendationReason,
        isNot(contains('less repeated')));
  });

  test(
      'multiple flags or an explicit conflicting rank suppress recommendation claims',
      () {
    for (final routes in [
      [fixture(), fixture(id: 'second', rank: 2)],
      [fixture(rank: 2)],
      [fixture(), fixture(id: 'second', rank: 1, recommended: false)],
    ]) {
      final result = RoutePresentations(routes);
      expect(result.hasRecommendationConflict, isTrue);
      expect(result.recommended, isNull);
      expect(result.items.every((p) => !p.isRecommended), isTrue);
      expect(result.items.every((p) => p.recommendationReason == null), isTrue);
    }
  });

  test('verified distance and repeated sections produce concise shared reasons',
      () {
    final winner =
        fixture(features: {'isLoop': true, 'backtrackingRatio': 0.1});
    final alternative =
        fixture(id: 'other', rank: 2, recommended: false, distance: 4.45);
    final result = RoutePresentations([winner, alternative]);
    final recommended = result.recommended!;
    expect(
        recommended.recommendationReason, contains('Closest to your target'));
    expect(recommended.insight, 'About 10% of this route repeats');
    expect(recommended.recommendationReason!.split(' ').length,
        inInclusiveRange(18, 28));
    expect(recommended.insight!.split(' ').length, lessThanOrEqualTo(10));
    final withoutDistance = fixture(distance: 0, features: {});
    expect(
        RoutePresentations([withoutDistance, alternative])
            .recommended!
            .recommendationReason,
        isNot(contains('closest')));
  });

  test('only known preference notice templates are made more concise', () {
    final route = PathRoute.fromJson({
      ...fixture().toJson(),
      'preferenceNotice':
          'These requests could not be verified from available routing data: street lighting.'
    });
    expect(routePreferenceLimitation(route), 'Not verified: street lighting.');
    expect(routePreferenceLimitation(fixture()), isNull);
  });

  test('closest reason uses the actual pool count and distance shortfall', () {
    final routes = [
      fixture(distance: 4.29),
      fixture(id: 'b', rank: 2, recommended: false, distance: 4.22),
      fixture(id: 'c', rank: 3, recommended: false, distance: 4.10)
    ];
    final content = RoutePresentations(routes).recommended!.contentFor();
    expect(content.reason, contains('three available options'));
    expect(content.reason, contains('0.71 km short of the requested 5.00 km'));
    expect(content.reason!.split(' ').length, inInclusiveRange(18, 28));
    expect(content.planningTip, contains('Revisit route planning'));
    expect(content.planningTip, isNot(contains('longer alternatives')));
    expect(content.planningTip!.split(' ').length, inInclusiveRange(10, 18));
  });

  test(
      'tips describe available longer options, extra distance, or repeated ground',
      () {
    final short = RoutePresentations([
      fixture(distance: 4.29),
      fixture(id: 'b', rank: 2, recommended: false, distance: 4.45)
    ]).recommended!;
    expect(short.contentFor().planningTip,
        contains('compare the longer alternatives'));
    final long = RoutePresentations([fixture(distance: 5.35)]).recommended!;
    expect(
        long.contentFor().planningTip, contains('0.35 km of extra distance'));
    final repeated = RoutePresentations([
      fixture(distance: 5, features: {'isLoop': true, 'retraceRatio': 0.12})
    ]).recommended!;
    expect(repeated.contentFor().planningTip, contains('check the map'));
    expect(repeated.insight, 'About 12% of this route repeats');
    final exact = RoutePresentations([fixture(distance: 5)]).recommended!;
    expect(exact.contentFor().planningTip, isNull);
    for (final tip in [
      short.contentFor().planningTip!,
      long.contentFor().planningTip!,
      repeated.contentFor().planningTip!
    ]) {
      expect(tip.split(' ').length, inInclusiveRange(10, 18));
    }
  });

  test('outside-tolerance tips never refer to alternatives that do not exist',
      () {
    PathRoute outside(int rank) => PathRoute.fromJson({
          ...fixture(
                  rank: rank,
                  id: 'outside-$rank',
                  distance: 3,
                  recommended: rank == 1)
              .toJson(),
          'maximumDistanceDeviationKm': 0.5,
          'closeCandidateAvailable': false
        });
    expect(
        RoutePresentations([outside(1)]).recommended!.contentFor().planningTip,
        isNot(contains('alternatives')));
    expect(
        RoutePresentations([outside(1), outside(2)])
            .recommended!
            .contentFor()
            .planningTip,
        contains('Open the alternatives'));
  });

  test('navigation evidence reformats with units and preserves tiny deviations',
      () async {
    final units = UnitPreferences();
    await units.initialized;
    addTearDown(units.dispose);
    final selected = RoutePresentations([fixture(distance: 4.29)]).recommended!;
    expect(selected.contentFor(units: units).reason, contains('0.71 km short'));
    await units.setSystem(UnitSystem.imperial);
    expect(selected.contentFor(units: units).reason, contains('0.44 mi short'));
    expect(selected.contentFor(units: units).planningTip, contains('3.11 mi'));
    final tiny = RoutePresentations([fixture(distance: 5.001)])
        .recommended!
        .contentFor();
    expect(tiny.reason, contains('less than 0.01 km beyond'));
    expect(tiny.reason, isNot(contains('matches')));
  });

  test('ties, missing metrics, and normalized non-loop ratios stay truthful',
      () {
    final tie = RoutePresentations([
      fixture(distance: 5.5),
      fixture(id: 'b', rank: 2, recommended: false, distance: 4.5)
    ]).recommended!;
    expect(tie.contentFor().reason, startsWith('One of the closest'));
    final missing = PathRoute.fromJson({
      ...fixture(distance: 0, features: {}).toJson(),
      'targetDistanceKm': 0
    });
    expect(RoutePresentations([missing]).recommended!.contentFor().planningTip,
        isNull);
    expect(RoutePresentations([missing]).recommended!.contentFor().reason,
        isNot(contains('NaN')));
    expect(
        RoutePresentations([
          fixture(features: {'isLoop': false, 'backtrackingRatio': 0})
        ]).items.single.insight,
        isNull);
    expect(
        RoutePresentations([
          fixture(features: {'isLoop': true, 'backtrackingRatio': 0})
        ]).items.single.insight,
        'No repeated sections measured');
  });
}
