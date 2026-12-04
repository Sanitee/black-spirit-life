import 'package:flutter/material.dart';

import '../../domain/state/planner_state.dart';
import '../../visual/components/retained_asset_image.dart';
import '../../visual/foundations/theme_spec.dart';

/// Plays a loading scene and follows the system motion preference.
class MarketSpiritScene extends StatelessWidget {
  const MarketSpiritScene({
    required this.spirit,
    this.preview = false,
    this.openingFrame,
    super.key,
  });

  final MarketLoadingSpirit spirit;
  final bool preview;

  /// Lightweight first frame for a cold launch while the loop is decoding.
  final AssetImage? openingFrame;

  static const size = Size(864, 480);

  @override
  Widget build(BuildContext context) {
    final still = !preview && MediaQuery.disableAnimationsOf(context);
    final asset = switch (spirit) {
      MarketLoadingSpirit.blossom =>
        still
            ? 'assets/scenes/market-courier-rest.webp'
            : 'assets/scenes/market-courier.webp',
      MarketLoadingSpirit.smoke =>
        still
            ? 'assets/scenes/market-smoke-rest.webp'
            : 'assets/scenes/market-smoke.webp',
    };
    return RepaintBoundary(
      key: const ValueKey('market-spirit-stage'),
      child: SizedBox.fromSize(
        size: size,
        child: Image.asset(
          asset,
          key: ValueKey(asset),
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          frameBuilder: openingFrame == null || still
              ? null
              : (context, child, frame, synchronous) {
                  if (frame != null || synchronous) return child;
                  return Image(
                    image: openingFrame!,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => child,
                  );
                },
          errorBuilder: (context, _, _) => RetainedAssetFailure(
            assetLabel: 'Loading scene',
            background: context.visualTheme.palette.surface,
            foreground: context.visualTheme.palette.text,
          ),
        ),
      ),
    );
  }
}
