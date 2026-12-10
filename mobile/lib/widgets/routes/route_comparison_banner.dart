import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

/// Concise route evidence shared by the comparison panel and selected route.
class RouteInsightContentView extends StatelessWidget {
  const RouteInsightContentView(
      {super.key, required this.reason, this.planningTip, this.heading});

  final String? reason;
  final String? planningTip;
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (heading != null) ...[
        Semantics(
            header: true,
            child: Text(heading!, style: theme.textTheme.titleSmall)),
        const SizedBox(height: AppSpacing.sm),
      ],
      if (reason != null) Text(reason!, style: theme.textTheme.bodyMedium),
      if (planningTip != null) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Divider(
              height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(
              child: Icon(Icons.lightbulb_outline,
                  size: AppSizes.compactIcon, color: colors.onSurfaceVariant)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Text('Planning tip', style: theme.textTheme.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(planningTip!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant)),
              ])),
        ]),
      ],
    ]);
  }
}

class RouteComparisonBanner extends StatelessWidget {
  const RouteComparisonBanner(
      {super.key,
      required this.name,
      required this.insight,
      required this.usesAiComparison,
      this.planningTip});

  final String insight;
  final String name;
  final bool usesAiComparison;
  final String? planningTip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
                colors.surfaceContainer.withValues(alpha: 0.45),
                colors.surface),
            borderRadius: BorderRadius.circular(AppRadii.panel),
            border:
                Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      usesAiComparison
                          ? 'AI recommendation'
                          : 'Route recommendation',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: colors.onSurfaceVariant)),
                  const SizedBox(height: AppSpacing.xs),
                  Semantics(
                      header: true,
                      child: Text(name, style: theme.textTheme.titleLarge)),
                  const SizedBox(height: AppSpacing.md),
                  RouteInsightContentView(
                      reason: insight, planningTip: planningTip),
                ]),
          ),
        ));
  }
}
