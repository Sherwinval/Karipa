import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';

/// Official artwork, including its opaque background and original proportions.
class KaripaLogo extends StatelessWidget {
  const KaripaLogo({
    super.key,
    this.width = 200,
    this.showWordmark = true,
    this.horizontal = false,
    this.blendBackground = false,
  }) : _toolbar = false;

  const KaripaLogo.toolbar({super.key})
      : width = 132,
        showWordmark = true,
        horizontal = true,
        blendBackground = true,
        _toolbar = true;

  final double width;
  final bool showWordmark;
  final bool horizontal;
  final bool blendBackground;
  final bool _toolbar;

  static const _emblemAsset = 'assets/branding/karipa-logo.png';
  static const _wordmarkAsset = 'assets/branding/karipa-wordmark.png';
  // Match the opaque backdrop sampled at the edges of the two PNGs.
  static const _artworkBacking = Color(0xFF1B1E28);

  Widget _artwork(String path) {
    Widget image = Image.asset(path, fit: BoxFit.contain);
    if (blendBackground) {
      // Blend the outer background margin into the shared backing.
      final edge = _toolbar ? 0.08 : 0.04;
      for (final vertical in [false, true]) {
        image = ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: vertical ? Alignment.topCenter : Alignment.centerLeft,
            end: vertical ? Alignment.bottomCenter : Alignment.centerRight,
            colors: const [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent
            ],
            stops: [0, edge, 1 - edge, 1],
          ).createShader(bounds),
          child: image,
        );
      }
    }
    return image;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Karipa',
      image: true,
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          child: _toolbar
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: _artworkBacking,
                    borderRadius: BorderRadius.circular(AppRadii.control),
                    border: scheme.brightness == Brightness.dark
                        ? Border.all(color: scheme.outlineVariant)
                        : null,
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox.square(
                            dimension: 36, child: _artwork(_emblemAsset)),
                        SizedBox(
                          height: 44,
                          child: AspectRatio(
                            aspectRatio: 2752 / 1536,
                            child: _artwork(_wordmarkAsset),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : horizontal && showWordmark
                  ? Row(children: [
                      Expanded(child: _artwork(_emblemAsset)),
                      Expanded(flex: 3, child: _artwork(_wordmarkAsset)),
                    ])
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _artwork(_emblemAsset),
                        if (showWordmark) _artwork(_wordmarkAsset),
                      ],
                    ),
        ),
      ),
    );
  }
}
