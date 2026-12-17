import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';
import 'package:provider/provider.dart';
import '../services/unit_preferences.dart';
import 'karipa_button.dart';
import 'karipa_feedback.dart';
import 'section_heading.dart';
import 'karipa_logo.dart';
import 'main_navigation_bar.dart';
import 'main_tab_scope.dart';
import 'home/home_panel.dart';
import 'home/home_activity_icon.dart';
export 'home/home_recent_activity_row.dart';

/// Home presentation only. The screen owns fetching, totals and navigation.
class HomeDashboard extends StatelessWidget {
  final String userName;
  final bool isLoading;
  final String distance;
  final String activityCount;
  final String activeTime;
  final String calories;
  final List<Widget> recentActivities;
  final int currentIndex;
  final Future<void> Function() onRefresh;
  final ValueChanged<int> onNavigationTapped;
  final VoidCallback onProfile;
  final VoidCallback onStartActivity;
  final VoidCallback onViewAll;

  const HomeDashboard(
      {super.key,
      required this.userName,
      required this.isLoading,
      required this.distance,
      required this.activityCount,
      required this.activeTime,
      required this.calories,
      required this.recentActivities,
      required this.currentIndex,
      required this.onRefresh,
      required this.onNavigationTapped,
      required this.onProfile,
      required this.onStartActivity,
      required this.onViewAll});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final units = context.watch<UnitPreferences>();

    return MainSection(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        automaticallyImplyLeading: MainTabScope.maybeOf(context) == null,
        toolbarHeight: kToolbarHeight,
        titleSpacing: AppSpacing.pageMargin(MediaQuery.sizeOf(context).width),
        title: const KaripaLogo.toolbar(),
        flexibleSpace: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(builder: (context, constraints) {
            return Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.pageMargin(constraints.maxWidth),
                ),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
                  child: SizedBox(
                    width: double.infinity,
                    height: 1,
                    child: ColoredBox(
                      color: scheme.brightness == Brightness.light
                          ? KaripaLightSurfaces.homeHeaderDivider
                          : scheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
            child: IconButton(
              constraints: const BoxConstraints(
                  minWidth: AppSizes.touchTarget,
                  minHeight: AppSizes.touchTarget),
              tooltip: 'Open profile',
              onPressed: onProfile,
              icon: const Icon(Icons.account_circle_outlined),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: RefreshIndicator(
          onRefresh: onRefresh,
          color: scheme.onPrimary,
          backgroundColor: scheme.primary,
          child: LayoutBuilder(builder: (context, constraints) {
            final margin = AppSpacing.pageMargin(constraints.maxWidth);
            return SingleChildScrollView(
              key: const ValueKey('home-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(margin, AppSpacing.lg, margin,
                  AppSpacing.xl + MediaQuery.paddingOf(context).bottom),
              child: Center(
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _HomeStart(userName: userName, onStart: onStartActivity),
                      const SizedBox(height: AppSpacing.xl),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.xs,
                        children: [
                          const SectionHeading(title: 'Your progress'),
                          Text('All-time',
                              style: theme.textTheme.labelMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (isLoading) ...[
                        const KaripaProgress(label: 'Updating activity totals'),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      _HomeStats(
                        distance: distance,
                        activityCount: activityCount,
                        activeTime: activeTime,
                        calories: calories,
                        distanceUnit: units.distanceUnit,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        children: [
                          const SectionHeading(title: 'Recent activities'),
                          TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(
                                  AppSizes.touchTarget, AppSizes.touchTarget),
                            ),
                            onPressed: onViewAll,
                            child: const Text('View all'),
                          ),
                        ],
                      ),
                      if (isLoading)
                        const KaripaProgress(label: 'Loading recent activities')
                      else if (recentActivities.isEmpty)
                        const _HomeEmptyHistory()
                      else
                        for (final (index, activity)
                            in recentActivities.indexed) ...[
                          if (index > 0)
                            Divider(
                              height: 1,
                              color:
                                  scheme.outlineVariant.withValues(alpha: 0.70),
                            ),
                          activity,
                        ],
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
      bottomNavigationBar: MainNavigationBar(
        currentIndex: currentIndex,
        onTap: onNavigationTapped,
      ),
    );
  }
}

class _HomeStart extends StatelessWidget {
  const _HomeStart({required this.userName, required this.onStart});

  final String userName;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final type = theme.textTheme;
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final supporting = light
        ? KaripaLightSurfaces.homeHeroSupporting
        : scheme.onSecondaryContainer;
    final primaryAction = theme.filledButtonTheme.style;
    final actionStyle = (light
            ? _lightAction.merge(primaryAction)
            : primaryAction ?? const ButtonStyle())
        .copyWith(textStyle: WidgetStatePropertyAll(type.labelLarge));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: light ? KaripaLightSurfaces.homeHero : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadii.panel),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Hello, $userName',
                style: type.labelMedium?.copyWith(color: supporting)),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              header: true,
              child: Text('Make your next move.',
                  style: type.headlineMedium?.copyWith(
                      color: light
                          ? KaripaLightSurfaces.homeHeroHeadline
                          : scheme.onPrimaryContainer)),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('Walk, jog, run, or cycle.',
                style: type.bodyMedium?.copyWith(color: supporting)),
            const SizedBox(height: AppSpacing.lg),
            FilledButtonTheme(
              data: FilledButtonThemeData(style: actionStyle),
              child: KaripaButton(
                label: 'Start activity',
                icon: Icons.arrow_outward,
                onPressed: onStart,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton.icon(
              style: light ? _lightShortcut : _shortcut,
              onPressed: () => Navigator.pushNamed(context, '/favorites'),
              icon: Icon(Icons.favorite_border,
                  color: KaripaGreenAccent.savedRoutesIcon(theme.brightness)),
              label: const Text('Saved routes', textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }

  static final _lightAction = FilledButton.styleFrom(
    backgroundColor: KaripaLightSurfaces.homeHeroAction,
    foregroundColor: KaripaLightSurfaces.homeHeroActionForeground,
    disabledBackgroundColor: KaripaPalette.lightDisabled,
    disabledForegroundColor: KaripaPalette.ink,
    overlayColor: KaripaLightSurfaces.homeHeroActionForeground,
  ).copyWith(
    side: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) {
        return const BorderSide(color: KaripaPalette.lightOutline, width: 1.5);
      }
      if (states.contains(WidgetState.focused)) {
        return const BorderSide(color: KaripaPalette.ink, width: 3);
      }
      return const BorderSide(
          color: KaripaLightSurfaces.homeHeroAction, width: 1.5);
    }),
  );

  static final _shortcut = TextButton.styleFrom(
    minimumSize: const Size.square(AppSizes.touchTarget),
  );

  static final _lightShortcut = _shortcut
      .merge(TextButton.styleFrom(
        foregroundColor: KaripaLightSurfaces.homeHeroSupporting,
        disabledForegroundColor: KaripaLightSurfaces.homeHeroSupporting,
      ))
      .copyWith(
        side: WidgetStateProperty.resolveWith((states) => states
                .contains(WidgetState.focused)
            ? const BorderSide(color: KaripaLightSurfaces.homeHeroSupporting)
            : BorderSide.none),
      );
}

class _HomeStats extends StatelessWidget {
  const _HomeStats({
    required this.distance,
    required this.activityCount,
    required this.activeTime,
    required this.calories,
    required this.distanceUnit,
  });

  final String distance;
  final String activityCount;
  final String activeTime;
  final String calories;
  final String distanceUnit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle =
        theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    final caloriesAvailable = calories != 'Unavailable';

    return DecoratedBox(
      decoration: homePanel(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(builder: (context, constraints) {
              final metrics = [
                _HomeMetric(
                  label: 'Distance',
                  value: distance,
                  unit: distanceUnit,
                  style: theme.textTheme.displaySmall,
                ),
                _HomeMetric(
                    label: 'Activities',
                    value: activityCount,
                    style: theme.textTheme.titleMedium),
                _HomeMetric(
                    label: 'Active time',
                    value: activeTime,
                    style: theme.textTheme.titleMedium),
              ];
              if (constraints.maxWidth < 260 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18) {
                return Wrap(
                  spacing: AppSpacing.xl,
                  runSpacing: AppSpacing.md,
                  children: metrics,
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 4, child: metrics[0]),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(flex: 3, child: metrics[1]),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(flex: 3, child: metrics[2]),
                ],
              );
            }),
            const SizedBox(height: AppSpacing.md),
            Divider(
              height: 1,
              color: theme.brightness == Brightness.light
                  ? KaripaLightSurfaces.supportingBorder
                  : scheme.outlineVariant,
            ),
            ExpansionTile(
              minTileHeight: AppSizes.touchTarget,
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
              expandedAlignment: AlignmentDirectional.centerStart,
              shape: const Border(),
              collapsedShape: const Border(),
              expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
                  ? AnimationStyle.noAnimation
                  : null,
              title: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.md,
                children: [
                  Text('Est. calories', style: labelStyle),
                  Text(
                    caloriesAvailable ? '$calories kcal' : '—',
                    semanticsLabel: caloriesAvailable
                        ? null
                        : 'Estimated calories unavailable',
                    style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              children: [
                Text(
                    '${caloriesAvailable ? '' : 'No applicable estimates are available. '}'
                    'Only activities with an applicable MET estimate are included. Estimates are provisional and adviser review is pending.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeMetric extends StatelessWidget {
  const _HomeMetric(
      {required this.label,
      required this.value,
      required this.style,
      this.unit});

  final String label;
  final String value;
  final String? unit;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: AppSpacing.xs),
        Text.rich(
          TextSpan(text: value, children: [
            if (unit != null) TextSpan(text: ' $unit', style: labelStyle),
          ]),
          style: style?.copyWith(
            color: theme.colorScheme.primary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _HomeEmptyHistory extends StatelessWidget {
  const _HomeEmptyHistory();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: HomeActivityIcon(
                icon: Icons.history, background: theme.colorScheme.surface),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your first activity starts here.',
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.xs),
                Text('Completed activities will appear here.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
