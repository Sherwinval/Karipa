import 'package:flutter/material.dart';

import '../../theme/design_tokens.dart';
import 'leaderboard_cards.dart';

class LeaderboardControls extends StatelessWidget {
  const LeaderboardControls({
    super.key,
    required this.period,
    required this.activities,
    required this.activityIndex,
    required this.onWeek,
    required this.onActivity,
  });

  final String period;
  final List<String> activities;
  final int activityIndex;
  final VoidCallback onWeek;
  final ValueChanged<int>? onActivity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = theme.textTheme.labelMedium!;
    const iconSize = AppSizes.compactIcon;
    const padding = EdgeInsets.symmetric(
        horizontal: AppSpacing.md, vertical: AppSpacing.sm);
    const minimumSize = Size(0, AppSizes.touchTarget);
    final style = OutlinedButton.styleFrom(
      minimumSize: minimumSize,
      padding: padding,
      foregroundColor: colors.onSurface,
      backgroundColor: colors.surface,
      side: BorderSide(color: colors.outline),
      textStyle: label,
    );

    Widget contents(String text, {bool expanded = false}) => Row(
          children: [
            Expanded(child: Text(text)),
            const SizedBox(width: AppSpacing.xs),
            Icon(expanded ? Icons.expand_less : Icons.expand_more,
                color: colors.primary, size: iconSize),
          ],
        );

    final date = OutlinedButton(
      key: const ValueKey('leaderboard-week'),
      style: style,
      onPressed: onWeek,
      child: contents(period),
    );

    double labelWidth(String text) =>
        leaderboardTextSize(context, TextSpan(text: text, style: label)).width;
    final longestOption =
        activities.map(labelWidth).reduce((a, b) => a > b ? a : b);

    final filter = LayoutBuilder(builder: (context, constraints) {
      final viewport = MediaQuery.sizeOf(context).width -
          MediaQuery.paddingOf(context).horizontal -
          2 * AppSpacing.md;
      final menuWidth = (longestOption + 64)
          .clamp(
            constraints.maxWidth.clamp(0, viewport),
            viewport,
          )
          .toDouble();
      return MenuAnchor(
        consumeOutsideTap: true,
        crossAxisUnconstrained: false,
        alignmentOffset: const Offset(0, AppSpacing.xs),
        style: MenuStyle(
          alignment: AlignmentDirectional.bottomStart,
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          side:
              WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
          elevation: const WidgetStatePropertyAll(3),
          shadowColor:
              WidgetStatePropertyAll(Colors.black.withValues(alpha: 0.20)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(vertical: AppSpacing.xs)),
          fixedSize: WidgetStatePropertyAll(Size(menuWidth, double.infinity)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control))),
        ),
        menuChildren: [
          for (final (index, activity) in activities.indexed)
            MenuItemButton(
              style: MenuItemButton.styleFrom(
                minimumSize: Size(menuWidth, AppSizes.touchTarget),
                foregroundColor:
                    index == activityIndex ? colors.primary : colors.onSurface,
                backgroundColor:
                    index == activityIndex ? colors.primaryContainer : null,
                textStyle: label,
              ),
              trailingIcon: index == activityIndex
                  ? const Icon(Icons.check, size: iconSize)
                  : const SizedBox(width: iconSize),
              onPressed: () => onActivity?.call(index),
              child: Semantics(
                  selected: index == activityIndex, child: Text(activity)),
            ),
        ],
        builder: (context, controller, child) => Semantics(
          expanded: controller.isOpen,
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey('leaderboard-activity'),
              style: style.copyWith(
                backgroundColor:
                    WidgetStatePropertyAll(colors.primaryContainer),
              ),
              onPressed: onActivity == null
                  ? null
                  : () => controller.isOpen
                      ? controller.close()
                      : controller.open(),
              child: contents(activities[activityIndex],
                  expanded: controller.isOpen),
            ),
          ),
        ),
      );
    });

    return LayoutBuilder(builder: (context, constraints) {
      final controlChrome = padding.horizontal + iconSize + AppSpacing.sm;
      final dateWidth = labelWidth(period).ceilToDouble() + controlChrome;
      final activityWidth =
          labelWidth(activities[activityIndex]).ceilToDouble() + controlChrome;
      final available = constraints.maxWidth - AppSpacing.sm;
      if (dateWidth + activityWidth <= available) {
        return Row(children: [
          SizedBox(
            width: (available / 2).clamp(dateWidth, available - activityWidth),
            child: date,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: filter),
        ]);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          date,
          const SizedBox(height: AppSpacing.sm),
          filter,
        ],
      );
    });
  }
}

class LeaderboardSheet extends StatelessWidget {
  const LeaderboardSheet({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            const SizedBox(height: AppSpacing.lg),
            ...children,
          ],
        ),
      ),
    );
  }
}

class WeeklyRankStrip extends StatelessWidget {
  const WeeklyRankStrip({
    super.key,
    required this.summary,
    required this.onTap,
  });

  final String summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      key: const ValueKey('weekly-rank-strip'),
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.control),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text('Your weekly rank',
                          style: theme.textTheme.labelMedium),
                      Text(summary,
                          style: theme.textTheme.labelMedium!.copyWith(
                            color: colors.onSurface,
                            fontFeatures: leaderboardNumerals,
                            fontWeight: FontWeight.w800,
                          )),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(Icons.chevron_right, color: colors.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
