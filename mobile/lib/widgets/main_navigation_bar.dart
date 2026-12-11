import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';

class MainNavigationBar extends StatelessWidget {
  const MainNavigationBar(
      {super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const _destinations = [
    ('Home', Icons.dashboard_outlined, Icons.dashboard),
    ('Leaderboard', Icons.leaderboard_outlined, Icons.leaderboard),
    ('History', Icons.history_outlined, Icons.history),
    ('Profile', Icons.person_outline, Icons.person),
  ];
  static const _corners = BorderRadius.all(Radius.circular(28));
  static final _blur = ImageFilter.blur(sigmaX: 14, sigmaY: 14);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = KaripaNavigationMaterial.from(scheme);
    final useBlur = !MediaQuery.highContrastOf(context);
    final tint = useBlur ? glass.tint : glass.surface;
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      fontSize: 12,
      letterSpacing: 0,
    );
    final contents = Listener(
      behavior: HitTestBehavior.opaque,
      child: CustomPaint(
        foregroundPainter: _GlassRim(
          radius: _corners.topLeft,
          edge: glass.edge,
          light: glass.highlight,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0, 0.45, 1],
              colors: [
                Color.alphaBlend(glass.highlight, tint),
                tint,
                Color.alphaBlend(glass.reflection, tint),
              ],
            ),
          ),
          child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final widestLabel = TextPainter(
                      text: TextSpan(
                        text: _destinations[1].$1,
                        style: labelStyle.copyWith(fontWeight: FontWeight.w800),
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                    )..layout();
                    final labelWidth = widestLabel.width + AppSpacing.sm;
                    widestLabel.dispose();
                    if (labelWidth > constraints.maxWidth / 4) {
                      final leaderboardWidth = labelWidth.clamp(
                          constraints.maxWidth / 2,
                          constraints.maxWidth * 0.64);
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _row(context, labelStyle, glass, 0, 2,
                              leaderboardWidth: leaderboardWidth),
                          _row(context, labelStyle, glass, 2, 4),
                        ],
                      );
                    }
                    return _row(
                        context, labelStyle, glass, 0, _destinations.length);
                  },
                ),
              )),
        ),
      ),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: _corners,
            boxShadow: [
              BoxShadow(
                  color: glass.shadow,
                  blurRadius: 20,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: ClipRRect(
            borderRadius: _corners,
            child: useBlur
                ? BackdropFilter(filter: _blur, child: contents)
                : contents,
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, TextStyle style,
      KaripaNavigationMaterial glass, int start, int end,
      {double? leaderboardWidth}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = start; index < end; index++)
            if (index == 1 && leaderboardWidth != null)
              SizedBox(
                width: leaderboardWidth,
                child: _destination(context, index, style, glass),
              )
            else
              Expanded(child: _destination(context, index, style, glass)),
        ],
      ),
    );
  }

  Widget _destination(BuildContext context, int index, TextStyle style,
      KaripaNavigationMaterial glass) {
    final (label, icon, selectedIcon) = _destinations[index];
    final selected = index == currentIndex;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: _corners,
        onTap: () => onTap(index),
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSizes.touchTarget),
            padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.sm, horizontal: AppSpacing.xs),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                  decoration: selected
                      ? ShapeDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0, 0.65],
                            colors: [
                              Color.alphaBlend(
                                  glass.highlight, glass.selectionTint),
                              glass.selectionTint,
                            ],
                          ),
                          shape: StadiumBorder(
                              side: BorderSide(color: glass.selectionEdge)),
                        )
                      : null,
                  child: Icon(selected ? selectedIcon : icon,
                      size: AppSizes.compactIcon,
                      color:
                          selected ? scheme.onTertiaryContainer : glass.icon),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(label,
                    textAlign: TextAlign.center,
                    style: style.copyWith(
                      color: scheme.onSurface,
                      fontWeight: selected ? FontWeight.w800 : null,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassRim extends CustomPainter {
  const _GlassRim({
    required this.radius,
    required this.edge,
    required this.light,
  });

  final Radius radius;
  final Color edge;
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(bounds, radius);
    final glint = Color.alphaBlend(light, light);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0, 0.32, 0.72, 1],
        colors: [glint, edge, edge, light],
      ).createShader(bounds);
    canvas.drawRRect(shape.deflate(0.6), paint);
    paint
      ..strokeWidth = 0.9
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, 0.55, 1],
        colors: [glint, light.withValues(alpha: 0), light],
      ).createShader(bounds);
    canvas.drawRRect(shape.deflate(2.5), paint);
  }

  @override
  bool shouldRepaint(covariant _GlassRim oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.edge != edge ||
      oldDelegate.light != light;
}
