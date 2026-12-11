import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/route_model.dart';
import '../services/favorite_routes_provider.dart';
import '../services/unit_preferences.dart';
import '../theme/design_tokens.dart';
import '../widgets/green_accent_icon.dart';
import '../widgets/route_browsing_card.dart';
import '../widgets/route_map_widget.dart';
import 'route_presentation.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  bool _removalDialogOpen = false;
  List<PathRoute>? _removalSnapshot;

  Future<void> _confirmRemoval(PathRoute route) async {
    final provider = context.read<FavoriteRoutesProvider>();
    if (_removalDialogOpen || provider.loading || provider.saving) return;
    setState(() {
      _removalDialogOpen = true;
      // The provider removes optimistically. Keep this page stable while the
      // confirmation is open, including pending requests and failed retries.
      _removalSnapshot = provider.favorites;
    });
    try {
      final removed = await showDialog<bool>(
          context: context,
          animationStyle: MediaQuery.disableAnimationsOf(context)
              ? AnimationStyle.noAnimation
              : null,
          builder: (_) => _RemoveSavedRouteDialog(
              routeName: routeDisplayName(route),
              onRemove: () => provider.removeFavorite(route.id)));
      if (!mounted || removed != true) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Route removed from saved routes')));
    } finally {
      if (mounted) {
        setState(() {
          _removalDialogOpen = false;
          _removalSnapshot = null;
        });
      }
    }
  }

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
                  Text(routeDisplayName(route),
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (route.coordinates.length >= 2)
                    SizedBox(
                        height: 240,
                        child: RouteMapWidget(routePoints: route.coordinates)),
                  const SizedBox(height: 12),
                  Text(
                      '${routeMetricsLabel(route, context.read<UnitPreferences>())} · ${routeActivityLabel(route.activityType)}'),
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
                        'This older saved route has no route geometry. Plan a new route to save a complete route.'),
                ],
              ),
            )));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FavoriteRoutesProvider>();
    final routes = _removalSnapshot ?? provider.favorites;
    final units = context.watch<UnitPreferences>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canvas = colors.surface;
    return Scaffold(
      backgroundColor: canvas,
      appBar: routeAppBar(context, 'Saved routes',
          backgroundColor: canvas,
          action: IconButton(
              tooltip: 'Choose an activity to plan a route',
              icon: const Icon(Icons.add),
              onPressed: () =>
                  Navigator.pushNamed(context, '/activity_selection'))),
      body: SafeArea(
          top: false,
          child: LayoutBuilder(
              builder: (context, constraints) => provider.loading &&
                      routes.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: provider.loadFavorites,
                      child: ListView(
                          key: const PageStorageKey('saved-routes-scroll'),
                          padding: EdgeInsets.symmetric(
                              horizontal: routePageInset(
                                  MediaQuery.sizeOf(context).width),
                              vertical: AppSpacing.lg),
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            if (provider.error != null) ...[
                              const Text(
                                  'Could not load or update saved routes. Please try again.'),
                              TextButton(
                                  onPressed: provider.loadFavorites,
                                  child: const Text('Retry')),
                            ],
                            if (routes.isEmpty &&
                                provider.error == null &&
                                !provider.loading)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                    minHeight: math.max(
                                        0,
                                        constraints.maxHeight -
                                            AppSpacing.lg * 2)),
                                child: Center(
                                    child: _SavedRoutesEmptyState(
                                  onPlan: () => Navigator.pushNamed(
                                      context, '/activity_selection'),
                                )),
                              ),
                            for (final route in routes)
                              Padding(
                                  key: ValueKey(route.id),
                                  padding: const EdgeInsets.only(
                                      bottom: AppSpacing.lg),
                                  child: RouteBrowsingCard(
                                    name: routeDisplayName(route),
                                    activity:
                                        routeActivityLabel(route.activityType),
                                    activityIcon:
                                        routeActivityIcon(route.activityType),
                                    metrics: routeMetricsLabel(route, units),
                                    onView: () => _preview(context, route),
                                    preview: route.coordinates.length >= 2
                                        ? Semantics(
                                            image: true,
                                            label: 'Route map preview',
                                            child: SizedBox(
                                                height: 140,
                                                child: IgnorePointer(
                                                    child: RouteMapWidget(
                                                        routePoints:
                                                            route.coordinates,
                                                        interactive: false))))
                                        : const Text('Map preview unavailable'),
                                    actions: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          PopupMenuButton<String>(
                                            tooltip:
                                                'Options for ${routeDisplayName(route)}',
                                            enabled: !provider.saving &&
                                                !_removalDialogOpen,
                                            onSelected: (_) =>
                                                _rename(context, route),
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(
                                                  value: 'rename',
                                                  child: Text('Rename route'))
                                            ],
                                          ),
                                          Semantics(
                                              toggled: true,
                                              child: IconButton(
                                                tooltip:
                                                    'Remove ${routeDisplayName(route)} from saved routes',
                                                icon:
                                                    const Icon(Icons.favorite),
                                                color: colors.primary,
                                                onPressed: provider.loading ||
                                                        provider.saving ||
                                                        _removalDialogOpen
                                                    ? null
                                                    : () =>
                                                        _confirmRemoval(route),
                                              )),
                                        ]),
                                  )),
                          ])))),
    );
  }
}

class _SavedRoutesEmptyState extends StatelessWidget {
  const _SavedRoutesEmptyState({required this.onPlan});
  final VoidCallback onPlan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GreenAccentIcon(
            icon: Icons.favorite_border,
            accent: KaripaGreenAccent.supportingIcon(
                scheme.surface, scheme.brightness),
            size: 40,
            glyphSize: 28,
          ),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
              header: true,
              child: Text('No saved routes yet.',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center)),
          const SizedBox(height: AppSpacing.sm),
          Text('Tap the heart on a planned route to save it for later.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xl),
          FilledButton(
              onPressed: onPlan,
              child: const Text('Plan a route', textAlign: TextAlign.center)),
        ]),
      ),
    );
  }
}

class _RemoveSavedRouteDialog extends StatefulWidget {
  const _RemoveSavedRouteDialog(
      {required this.routeName, required this.onRemove});
  final String routeName;
  final Future<void> Function() onRemove;

  @override
  State<_RemoveSavedRouteDialog> createState() =>
      _RemoveSavedRouteDialogState();
}

class _RemoveSavedRouteDialogState extends State<_RemoveSavedRouteDialog> {
  bool _removing = false;
  String? _error;

  Future<void> _remove() async {
    if (_removing) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    try {
      await widget.onRemove();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _removing = false;
          _error = 'Could not update saved routes. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_removing,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.panel)),
        title: const Text('Remove this saved route?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '‘${widget.routeName}’ will be removed from your saved routes.'),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.lg),
              Semantics(
                  liveRegion: true,
                  child: Text(_error!,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: colors.error))),
            ],
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _removing ? null : () => Navigator.pop(context),
            child: const Text('Keep route'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
              minimumSize: const Size(48, 48),
            ),
            onPressed: _removing ? null : _remove,
            child: Wrap(
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_removing)
                  const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Removing saved route')),
                Text(_removing ? 'Removing…' : 'Remove'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
