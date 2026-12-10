part of 'active_tracking_screen.dart';

class _RecordingHeader extends StatelessWidget {
  const _RecordingHeader(
      {required this.activityName,
      required this.hasStarted,
      required this.paused,
      required this.onClose});
  final String activityName;
  final bool hasStarted;
  final bool paused;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(activityName, style: theme.textTheme.titleLarge),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(paused ? Icons.pause : Icons.circle,
                      size: paused ? 14 : 8,
                      color: hasStarted && !paused
                          ? scheme.error
                          : scheme.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                      child: Text(
                          !hasStarted
                              ? 'Ready'
                              : paused
                                  ? 'Paused'
                                  : 'Recording',
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: scheme.onSurfaceVariant))),
                ]),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close recording',
            icon: const Icon(Icons.close),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _RecordingWidth extends StatelessWidget {
  const _RecordingWidth({
    required this.child,
    this.horizontalInset = AppSpacing.lg,
  });

  final Widget child;
  final double horizontalInset;

  @override
  Widget build(BuildContext context) => Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalInset),
            child: child,
          ),
        ),
      );
}

class _RecordingPair extends StatelessWidget {
  const _RecordingPair(
      {required this.minColumnWidth,
      required this.first,
      required this.second});

  final double minColumnWidth;
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    final minimum =
        minColumnWidth * (MediaQuery.textScalerOf(context).scale(16) / 16);
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= minimum * 2 + AppSpacing.md) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: second),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: AppSpacing.md), second],
      );
    });
  }
}

class _RecordingControls extends StatelessWidget {
  const _RecordingControls({required this.first, required this.second});

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final stacked = constraints.maxWidth < 280 * textScale;
          final buttonWidth = stacked
              ? constraints.maxWidth
              : (constraints.maxWidth - AppSpacing.md) / 2;
          final label = TextPainter(
            text: TextSpan(
              text: 'Finish & review',
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
          )..layout(maxWidth: buttonWidth - 38);
          final height = (label.height + AppSpacing.md * 2)
              .clamp(AppSizes.buttonHeight, double.infinity);
          label.dispose();
          final firstButton = SizedBox(height: height, child: first);
          final secondButton = SizedBox(height: height, child: second);
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                firstButton,
                const SizedBox(height: AppSpacing.md),
                secondButton
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: firstButton),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: secondButton),
            ],
          );
        },
      );
}

class _RecordingMetric extends StatelessWidget {
  const _RecordingMetric(
      {required this.label,
      required this.value,
      required this.style,
      this.unit,
      this.semanticLabel});
  final String label;
  final String? value;
  final String? unit;
  final String? semanticLabel;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Semantics(
        label:
            '${semanticLabel ?? label}, ${value ?? 'unavailable'}${unit == null ? '' : ' $unit'}',
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: labelStyle),
          const SizedBox(height: AppSpacing.xs),
          Text.rich(
              TextSpan(text: value ?? '—', children: [
                if (unit != null) TextSpan(text: ' $unit', style: labelStyle),
              ]),
              style: style?.copyWith(
                  color: value == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]));
  }
}

class _RecordingDisclosure extends StatelessWidget {
  const _RecordingDisclosure({
    super.key,
    required this.title,
    required this.details,
    this.icon,
    this.subtitle,
  });

  final String title;
  final String details;
  final IconData? icon;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      minTileHeight: AppSizes.touchTarget,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: AppSpacing.md),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      textColor: theme.colorScheme.onSurface,
      iconColor: theme.colorScheme.onSurfaceVariant,
      shape: const Border(),
      collapsedShape: const Border(),
      expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      leading: icon == null ? null : Icon(icon, size: AppSizes.compactIcon),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: theme.textTheme.bodySmall),
      children: [
        Text(details,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
