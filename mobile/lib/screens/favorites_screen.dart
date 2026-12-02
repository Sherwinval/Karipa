import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/route_model.dart';
import '../services/favorite_routes_provider.dart';
import '../services/unit_preferences.dart';
import '../widgets/favorite_route_button.dart';
import '../widgets/route_map_widget.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  Future<void> _rename(BuildContext context, PathRoute route) async {
    var editedName = route.name;
    final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Rename route'),
              content: TextFormField(
                  initialValue: route.name,
                  onChanged: (value) => editedName = value,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Route name')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                TextButton(
                    onPressed: () => Navigator.pop(context, editedName),
                    child: const Text('Save')),
              ],
            ));
    if (name == null || !context.mounted) return;
    try {
      await context
          .read<FavoriteRoutesProvider>()
          .renameFavorite(route.id, name);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Route renamed')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Could not rename route. Use a name of 1-120 characters and try again.')));
      }
    }
  }

  void _preview(BuildContext context, PathRoute route) {
    showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
                child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(route.name,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (route.coordinates.length >= 2)
                    SizedBox(
                        height: 240,
                        child: RouteMapWidget(routePoints: route.coordinates)),
                  const SizedBox(height: 12),
                  Text(
                      '${context.read<UnitPreferences>().formatDistance(route.distanceKm)}  /  ${route.activityType}  /  Est. ${route.formattedDuration}'),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                      onPressed: route.coordinates.length < 2
                          ? null
                          : () {
                              Navigator.pop(sheetContext);
                              Navigator.pushNamed(context, '/ready_to_start',
                                  arguments: {
                                    'route': route,
                                    'activity': route.activityType,
                                  });
                            },
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Start This Route')),
                  if (route.coordinates.length < 2)
                    const Text(
                        'This older favorite has no route geometry. Plan a new route to save a complete favorite.'),
                ],
              ),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FavoriteRoutesProvider>();
    final units = context.watch<UnitPreferences>();
    return Scaffold(
      appBar: AppBar(title: const Text('Favorites'), actions: [
        IconButton(
            tooltip: 'Plan a route',
            icon: const Icon(Icons.add),
            onPressed: () =>
                Navigator.pushNamed(context, '/activity_selection')),
      ]),
      body: provider.loading && provider.favorites.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: provider.loadFavorites,
              child: ListView(
                  padding: const EdgeInsets.all(16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (provider.error != null) ...[
                      const Text(
                          'Could not load or update favorites. Please try again.'),
                      TextButton(
                          onPressed: provider.loadFavorites,
                          child: const Text('Retry')),
                    ],
                    if (provider.favorites.isEmpty && provider.error == null)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Column(children: [
                            const Icon(Icons.favorite_border, size: 56),
                            const SizedBox(height: 16),
                            Text('Your favorite routes belong here',
                                style: Theme.of(context).textTheme.titleLarge,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 8),
                            const Text(
                                'Tap the heart on a planned route to save it for your next activity.',
                                textAlign: TextAlign.center),
                            const SizedBox(height: 20),
                            FilledButton(
                                onPressed: () => Navigator.pushNamed(
                                    context, '/activity_selection'),
                                child: const Text('Plan a new route')),
                          ])),
                    for (final route in provider.favorites)
                      Card(
                          key: ValueKey(route.id),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _preview(context, route),
                            child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (route.coordinates.length >= 2)
                                        ExcludeSemantics(
                                            child: SizedBox(
                                                height: 140,
                                                child: IgnorePointer(
                                                    child: RouteMapWidget(
                                                        routePoints:
                                                            route.coordinates,
                                                        interactive: false)))),
                                      Row(children: [
                                        Expanded(
                                            child: Text(route.name,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium)),
                                        IconButton(
                                            tooltip: 'Rename route',
                                            icon:
                                                const Icon(Icons.edit_outlined),
                                            onPressed: provider.saving
                                                ? null
                                                : () =>
                                                    _rename(context, route)),
                                        FavoriteRouteButton(route: route),
                                      ]),
                                      Align(
                                          alignment: Alignment.centerLeft,
                                          child: Chip(
                                              label: Text(route.activityType))),
                                      Text(
                                          '${units.formatDistance(route.distanceKm)}  /  Est. ${route.formattedDuration}'),
                                      const SizedBox(height: 8),
                                      const Text('View route',
                                          textAlign: TextAlign.end),
                                    ])),
                          )),
                  ])),
    );
  }
}
