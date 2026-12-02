import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/route_model.dart';
import '../services/favorite_routes_provider.dart';
import '../theme/design_tokens.dart';

class FavoriteRouteButton extends StatelessWidget {
  const FavoriteRouteButton({super.key, required this.route});
  final PathRoute route;

  @override
  Widget build(BuildContext context) {
    // Screens can also be embedded without the app's providers (e.g. previews).
    final favorites = context.watch<FavoriteRoutesProvider?>();
    final selected = favorites?.isFavorite(route) ?? false;
    return Semantics(
      toggled: selected,
      child: IconButton(
        tooltip: selected ? 'Remove from favorites' : 'Add to favorites',
        color: selected ? KaripaPalette.coral : null,
        icon: Icon(selected ? Icons.favorite : Icons.favorite_border),
        onPressed: favorites == null ||
                favorites.loading ||
                favorites.saving ||
                (!selected && route.coordinates.length < 2)
            ? null
            : () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await favorites.toggleFavorite(route);
                  if (!context.mounted) return;
                  messenger.showSnackBar(SnackBar(
                      content: Text(selected
                          ? 'Route removed from favorites'
                          : 'Route added to favorites')));
                } catch (_) {
                  if (!context.mounted) return;
                  messenger.showSnackBar(const SnackBar(
                      content: Text(
                          'Could not update favorites. Please try again.')));
                }
              },
      ),
    );
  }
}
