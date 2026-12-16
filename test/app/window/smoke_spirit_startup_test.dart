import 'dart:async';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/application_bootstrap.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_spirit_scene.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  testWidgets('a saved water theme opens on its own loading artwork', (
    tester,
  ) async {
    final pending = Completer<ApplicationBundle>();
    for (final (hint, asset) in [
      ('blue-below/theme', 'water-stage-blue-below'),
      ('koi-rain/theme', 'water-stage-koi-rain'),
      ('stillwater/theme', 'water-stage-stillwater'),
      ('stillwater/blossom', 'scenes/market-courier'),
      ('invalid/theme', 'scenes/market-smoke'),
    ]) {
      await tester.pumpWidget(
        BdoCraftPlannerApp(
          enableOpportunityAutoCheck: false,
          startupArtwork: Future.value(hint),
          applicationFuture: pending.future,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(
          ValueKey(
            asset.startsWith('water-stage-') ? asset : 'assets/$asset.webp',
          ),
        ),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('a cold launch draws and advances the shared smoke loop', (
    tester,
  ) async {
    final pending = Completer<ApplicationBundle>();
    await tester.pumpWidget(
      BdoCraftPlannerApp(
        enableOpportunityAutoCheck: false,
        applicationFuture: pending.future,
      ),
    );
    final loop = find.byKey(const ValueKey('assets/scenes/market-smoke.webp'));
    expect(loop, findsOneWidget);
    expect(
      tester
          .widgetList<Image>(find.byType(Image))
          .any(
            (image) =>
                image.image ==
                const AssetImage('assets/scenes/market-smoke-opening.webp'),
          ),
      isTrue,
    );
    final raw = find.descendant(of: loop, matching: find.byType(RawImage));
    ui.Image? first;
    bool advanced = false;
    try {
      for (var i = 0; i < 250 && !advanced; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (raw.evaluate().length != 1) continue;
        if (find
            .descendant(of: loop, matching: find.byType(Image))
            .evaluate()
            .isNotEmpty) {
          continue;
        }
        final current = tester.widget<RawImage>(raw).image;
        if (current == null) continue;
        first ??= current.clone();
        advanced = !first.isCloneOf(current);
      }
      expect(advanced, isTrue);
    } finally {
      first?.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('startup follows reduced motion and fits a compact window', (
    tester,
  ) async {
    configureApplicationTestSurface(tester, const Size(500, 300));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      BdoCraftPlannerApp(
        enableOpportunityAutoCheck: false,
        applicationFuture: Completer<ApplicationBundle>().future,
      ),
    );
    final still = find.byKey(
      const ValueKey('assets/scenes/market-smoke-rest.webp'),
    );
    expect(still, findsOneWidget);
    expect(
      find.byKey(const ValueKey('assets/scenes/market-smoke.webp')),
      findsNothing,
    );
    final bounds = tester.getRect(still);
    expect(bounds.width, greaterThan(350));
    expect(bounds.left, greaterThanOrEqualTo(0));
    expect(bounds.right, lessThanOrEqualTo(500));
    expect(bounds.bottom, lessThanOrEqualTo(300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('bootstrap failure replaces a running cue without delay', (
    tester,
  ) async {
    final pending = Completer<ApplicationBundle>();
    await tester.pumpWidget(
      BdoCraftPlannerApp(
        enableOpportunityAutoCheck: false,
        applicationFuture: pending.future,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MarketSpiritScene), findsOneWidget);

    pending.completeError(StateError('bootstrap stopped'));
    await tester.pump(); // Deliver the completed future.
    await tester.pump(); // Paint the scheduled error frame.

    expect(find.byType(MarketSpiritScene), findsNothing);
    expect(find.textContaining('bootstrap stopped'), findsOneWidget);
  });

  testWidgets('a ready planner replaces a running cue without splash delay', (
    tester,
  ) async {
    configureApplicationTestSurface(tester, const Size(1575, 987));
    final harness = (await tester.runAsync(ApplicationTestHarness.create))!;
    final pending = Completer<ApplicationBundle>();
    await tester.pumpWidget(
      BdoCraftPlannerApp(
        enableOpportunityAutoCheck: false,
        applicationFuture: pending.future,
        marketGateway: const EmptyMarketGateway(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MarketSpiritScene), findsOneWidget);

    pending.complete(harness.bundle);
    await tester.pump();
    await tester.pump();

    expect(find.byType(MarketSpiritScene), findsNothing);
    expect(find.byType(PlannerView), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(harness.dispose);
  });
}
