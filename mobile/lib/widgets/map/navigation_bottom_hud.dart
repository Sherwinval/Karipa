import 'package:flutter/material.dart';
import '../../theme/design_tokens.dart';

class NavigationBottomHud extends StatelessWidget {
  const NavigationBottomHud(
      {super.key,
      required this.hasStarted,
      required this.paused,
      required this.onToggle,
      required this.onFinish,
      this.showTopDivider = true});

  final bool hasStarted;
  final bool paused;
  final VoidCallback onToggle;
  final VoidCallback? onFinish;
  final bool showTopDivider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
          border: showTopDivider
              ? Border(top: BorderSide(color: scheme.outlineVariant))
              : null),
      child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: AppSizes.contentMaxWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                child: LayoutBuilder(builder: (context, constraints) {
                  final stacked = constraints.maxWidth <
                      MediaQuery.textScalerOf(context).scale(14) * 18;
                  final style = FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
                      textStyle:
                          theme.textTheme.labelLarge?.copyWith(fontSize: 14));
                  final toggle = FilledButton(
                      onPressed: onToggle,
                      style: style,
                      child: Text(
                          !hasStarted
                              ? 'Start'
                              : paused
                                  ? 'Resume'
                                  : 'Pause',
                          textAlign: TextAlign.center));
                  final finish = OutlinedButton(
                      onPressed: onFinish,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          textStyle: theme.textTheme.labelLarge
                              ?.copyWith(fontSize: 14)),
                      child: const Text('Finish & review',
                          textAlign: TextAlign.center));
                  if (stacked) {
                    return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.sm,
                        children: [toggle, finish]);
                  }
                  return IntrinsicHeight(
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppSpacing.sm,
                          children: [
                        Expanded(child: toggle),
                        Expanded(child: finish)
                      ]));
                }),
              ),
            ),
          )),
    );
  }
}
