import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import 'karipa_button.dart';

/// Shared presentation for saved and recommended routes; callers own actions.
class RouteBrowsingCard extends StatelessWidget {
  const RouteBrowsingCard({
    super.key,
    required this.preview,
    required this.name,
    required this.activity,
    required this.activityIcon,
    required this.metrics,
    required this.actions,
    required this.onView,
    this.details = const [],
    this.recommendation,
    this.compactHeader = false,
  });

  final Widget preview;
  final String name;
  final String activity;
  final IconData activityIcon;
  final String metrics;
  final Widget actions;
  final VoidCallback onView;
  final List<Widget> details;
  final Widget? recommendation;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final supportingStyle =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.light
            ? colors.surface
            : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadii.panel),
        border:
            Border.all(color: colors.outlineVariant.withValues(alpha: 0.36)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.control),
                child: preview),
            const SizedBox(height: AppSpacing.lg),
            if (compactHeader)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Semantics(
                        header: true,
                        child: Text(name, style: theme.textTheme.titleMedium))),
                SizedBox.square(
                    dimension: AppSizes.touchTarget, child: actions),
              ])
            else ...[
              Semantics(
                  header: true,
                  child: Text(name, style: theme.textTheme.titleMedium)),
              const SizedBox(height: AppSpacing.xs),
              Row(children: [
                Icon(activityIcon, size: 20, color: colors.onSurfaceVariant),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(activity, style: supportingStyle)),
                actions,
              ]),
            ],
            if (recommendation != null) ...[
              const SizedBox(height: AppSpacing.xs),
              recommendation!,
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.xs),
            Text(metrics, style: theme.textTheme.titleSmall),
            ...details,
            const SizedBox(height: AppSpacing.md),
            Semantics(
                label: name,
                child: KaripaButton.secondary(
                    label: 'View route', onPressed: onView)),
          ],
        ),
      ),
    );
  }
}
