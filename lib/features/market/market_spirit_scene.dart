import 'package:flutter/material.dart';

import '../../domain/state/planner_state.dart';
import '../../visual/components/retained_asset_image.dart';
import '../../visual/foundations/theme_spec.dart';
import '../../visual/water/water_loading.dart';
import '../../visual/water/water_motion.dart';

/// Shares the saved animation with loading surfaces in the active workspace.
class LoadingSpiritScope
    extends InheritedNotifier<ValueNotifier<MarketLoadingSpirit>> {
  const LoadingSpiritScope({
    required ValueNotifier<MarketLoadingSpirit> selection,
    required super.child,
    super.key,
  }) : super(notifier: selection);

  static MarketLoadingSpirit of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<LoadingSpiritScope>()
          ?.notifier
          ?.value ??
      MarketLoadingSpirit.defaultValue;
}

class ApplicationLoadingSpirit extends StatelessWidget {
  const ApplicationLoadingSpirit({super.key});

  @override
  Widget build(BuildContext context) {
    final spirit = LoadingSpiritScope.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: MarketSpiritScene(
          spirit: spirit,
          openingFrame: AssetImage(
            spirit == MarketLoadingSpirit.smoke
                ? 'assets/scenes/market-smoke-opening.webp'
                : 'assets/scenes/market-courier-rest.webp',
          ),
        ),
      ),
    );
  }
}

/// Plays a loading scene and follows the system motion preference.
class MarketSpiritScene extends StatelessWidget {
  const MarketSpiritScene({
    required this.spirit,
    this.preview = false,
    this.openingFrame,
    this.waterPreview,
    super.key,
  });

  final MarketLoadingSpirit spirit;
  final bool preview;
  final ThemeSpec? waterPreview;

  /// Lightweight first frame for a cold launch while the loop is decoding.
  final AssetImage? openingFrame;

  static const size = Size(864, 480);

  @override
  Widget build(BuildContext context) {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    final theme = preview ? waterPreview : ThemeSpecScope.maybeOf(context);
    var selected = spirit;
    if (theme != null && theme.isWater) {
      final motion = context
          .dependOnInheritedWidgetOfExactType<WaterMotionScope>()
          ?.notifier
          ?.value
          .forTheme(theme.id);
      final override = preview
          ? null
          : MarketLoadingSpirit.fromName(motion?.loader);
      if (override == null) {
        return WaterLoading(spec: theme, still: still);
      }
      selected = override;
    }
    final asset = switch (selected) {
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
                    image: selected == spirit
                        ? openingFrame!
                        : AssetImage(
                            selected == MarketLoadingSpirit.smoke
                                ? 'assets/scenes/market-smoke-opening.webp'
                                : 'assets/scenes/market-courier-rest.webp',
                          ),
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
