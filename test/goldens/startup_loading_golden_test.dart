import 'dart:async';

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/application_bootstrap.dart';
import 'package:bdo_craft_planner_flutter/app_identity.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_spirit_scene.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_botanical_assets.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/application_test_harness.dart';

void main() {
  testWidgets('startup shows the Smoke Spirit on the open canvas', (
    tester,
  ) async {
    const goldenRoot = ValueKey<String>('startup-loading-golden-root');
    configureApplicationTestSurface(tester, const Size(1200, 752));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final pending = Completer<ApplicationBundle>();

    await tester.pumpWidget(
      RepaintBoundary(
        key: goldenRoot,
        child: BdoCraftPlannerApp(
          enableOpportunityAutoCheck: false,
          applicationFuture: pending.future,
        ),
      ),
    );
    final context = tester.element(find.byType(MarketSpiritScene));
    for (final asset in const [
      'assets/scenes/market-smoke-rest.webp',
      AppIdentity.appIconAssetPath,
      SakuraNightGardenSpec.blackenedCedarAssetPath,
      SakuraBotanicalAssets.titleSprig,
    ]) {
      await tester.runAsync(() => precacheImage(AssetImage(asset), context));
    }
    await tester.pump();

    await expectLater(
      find.byKey(goldenRoot),
      matchesGoldenFile('startup_loading_smoke_1200x752.png'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
