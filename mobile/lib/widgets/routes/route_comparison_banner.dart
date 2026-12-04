import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

class RouteComparisonBanner extends StatelessWidget {
  const RouteComparisonBanner({super.key, required this.insight});

  final String insight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Route comparison',
                style: theme.textTheme.titleSmall
                    ?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
            const SizedBox(height: AppSpacing.xs),
            Text(insight,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
          ],
        ),
      ),
    );
  }
}
