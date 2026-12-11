import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';

/// The supplied transparent symbol and wordmarks, at their original aspect ratios.
class KaripaLogo extends StatelessWidget {
  const KaripaLogo({
    super.key,
    this.width = 200,
    this.horizontal = false,
  }) : _height = null;

  const KaripaLogo.toolbar({super.key})
      : width = 132,
        horizontal = true,
        _height = 44;

  final double width;
  final bool horizontal;
  final double? _height;

  static const symbolAsset = 'assets/branding/karipa_symbol_green.png';
  static const lightWordmarkAsset = 'assets/branding/karipa_wordmark_light.png';
  static const darkWordmarkAsset = 'assets/branding/karipa_wordmark_dark.png';

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final symbol = Image.asset(symbolAsset, fit: BoxFit.contain);
    final wordmark = AspectRatio(
      aspectRatio: 2.75,
      child: FractionallySizedBox(
        // The supplied dark artwork has narrower transparent side margins.
        // Equalize optical width without trimming or stretching the artwork.
        widthFactor: dark ? 0.89 : 1,
        child: Image.asset(dark ? darkWordmarkAsset : lightWordmarkAsset,
            fit: BoxFit.contain, gaplessPlayback: true),
      ),
    );
    return Semantics(
      label: 'Karipa',
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: _height,
          child: horizontal
              ? Row(children: [
                  Expanded(flex: 3, child: symbol),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(flex: 8, child: wordmark),
                ])
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FractionallySizedBox(widthFactor: 0.60, child: symbol),
                    const SizedBox(height: AppSpacing.sm),
                    FractionallySizedBox(widthFactor: 0.78, child: wordmark),
                  ],
                ),
        ),
      ),
    );
  }
}
