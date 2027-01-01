import 'package:bdo_fishing_core/bdo_fishing_core.dart';
import 'package:flutter/widgets.dart';

import '../../visual/foundations/theme_spec.dart';
import '../market/market_spirit_scene.dart';

export 'package:bdo_fishing_core/bdo_fishing_core.dart'
    show FishDestination, FishLookup, FishPage;

/// Keep the same WebView and document when a workspace shortcut is chosen.
class FishPageScope extends InheritedWidget {
  const FishPageScope({required this.page, required super.child, super.key});

  final ValueNotifier<FishDestination?> page;

  static ValueNotifier<FishDestination?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FishPageScope>()?.page;

  @override
  bool updateShouldNotify(FishPageScope oldWidget) => oldWidget.page != page;
}

/// The accepted standalone Fish Companion beneath the shared application tabs.
class FishMapWorkspace extends StatelessWidget {
  const FishMapWorkspace({
    required this.runtimeHost,
    this.onPageStatusChanged,
    this.pageReadinessOverride,
    super.key,
  });

  final FishCompanionRuntimeHost runtimeHost;
  final ValueChanged<FishCompanionPageStatus>? onPageStatusChanged;
  final FishCompanionPageReadinessOverride? pageReadinessOverride;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeSpecScope.maybeOf(context);
    return FishCompanionView(
      page: FishPageScope.maybeOf(context),
      appearance: theme == null ? null : fishAppearanceForTheme(theme),
      runtimeHost: runtimeHost,
      loadingArtwork: const ApplicationLoadingSpirit(),
      onPageStatusChanged: onPageStatusChanged,
      pageReadinessOverride: pageReadinessOverride,
    );
  }
}

/// Fishing panels share application colors. The map and catch grades have their own key.
Map<String, String> fishAppearanceForTheme(ThemeSpec theme) {
  final p = theme.palette;
  String css(Color color) =>
      '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  return {
    'color-scheme': theme.brightness.name,
    '--map-heading-rule': theme.isSakuraNightGarden
        ? "url('/map-section-rule.png')"
        : 'none',
    '--map-rule-line': theme.isSakuraNightGarden
        ? 'transparent'
        : css(p.trimBright),
    '--bg': css(p.canvas),
    '--bg-soft': css(p.surfaceInset),
    '--surface': css(p.surface),
    '--surface-2': css(p.surfaceRaised),
    '--surface-3': css(p.surfaceInset),
    '--text': css(p.text),
    '--muted': css(p.textMuted),
    '--muted-2': css(p.textMuted),
    '--gold': css(p.primary),
    '--gold-soft': css(p.primaryBright),
    '--teal': css(p.primary),
    '--teal-dark': css(p.surfaceInset),
    '--host-trim': css(p.trim),
    '--host-success': css(p.success),
    '--host-warning': css(p.warning),
    '--host-danger': css(p.danger),
    '--host-on-primary': css(
      p.primary.computeLuminance() > .179
          ? const Color(0xff000000)
          : const Color(0xffffffff),
    ),
  };
}
