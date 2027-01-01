import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_preferences.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/choice_market_transport.dart';
import '../../support/imperial_market_fixture.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNativePreviewFonts);
  testWidgets(
    'Beta uses the Live exchange wallet and keeps Imperial estimates separate',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      rootBundle.clear();
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final store = OpportunitiesPreferenceStore(
        Directory(
          '${h.bundle.stateRepository.paths.applicationDirectory.path}/opportunities',
        ),
      );
      final market = (await t.runAsync(() async {
        await store.save(
          OpportunitiesPreferences()
            ..owned['wallet-890061'] = 1234
            ..owned['wallet-890062'] = 456,
        );
        final repo = SharedMarketRepository(
          utcNow: imperialFixtureTime,
          cacheStore: OpportunityMarketCacheStore(
            directory: h.temporaryDirectory,
          ),
          transport: ChoiceMarketTransport(),
          requestSpacing: Duration.zero,
          orderBookRequestSpacing: Duration.zero,
        );
        await repo.ready;
        await seedImperialPrices(h.temporaryDirectory, repo.now);
        return repo;
      }))!;
      h.bundle.controller.updateDocument(
        (d) => d.copyWith(cooking: d.cooking.copyWith(cookingMastery: 1894)),
        immediate: true,
      );
      h.bundle.controller.active.setInventoryStorageQuantity(
        locationId: 'unassigned',
        itemName: 'Sute Tea',
        text: '342',
      );
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 90));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 24)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> click(String key) async {
        await t.tap(find.byKey(ValueKey(key)));
        await settle();
      }

      final coins = find.byKey(const ValueKey('owned-coins'));
      String shown() => t.widget<TextField>(coins).controller!.text;
      Future<void> completeIo(Future<void> work) async {
        var done = false;
        final finish = work.whenComplete(() => done = true);
        for (var i = 0; i < 400 && !done; i++) {
          await t.pump(const Duration(milliseconds: 25));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(done, isTrue);
        await finish;
      }

      Future<void> expectSaved() async {
        final controller = t
            .widget<MarketWorkspace>(find.byType(MarketWorkspace))
            .walletController!;
        expect(controller.preferences.owned['wallet-890061'], 2345);
        await completeIo(controller.flush());
        final prefs = (await t.runAsync(() => store.load()))!;
        expect(prefs.owned, {'wallet-890061': 2345, 'wallet-890062': 456});
      }

      try {
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              theme: theme.materialTheme(),
              home: Scaffold(
                body: ApplicationWorkspace(
                  bundle: h.bundle,
                  marketGateway: const EmptyMarketGateway(),
                  sharedMarket: market,
                  enableOpportunityAutoCheck: false,
                  enableBetaUpdates: false,
                  diagnosticDeferFishPrewarm: true,
                  fishMapWorkspace: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
        await settle();
        await click('top-workspace-tab-market');
        await click('page-currencies');
        expect(shown(), '1234');
        await t.enterText(coins, '2345');
        await settle();
        await expectSaved();

        await click('page-imperial');
        await click('seal-link');
        expect(shown(), isNot('2345'));
        await t.enterText(coins, '30');
        await settle();
        expect(shown(), '30');
        await expectSaved();
        await click('wallet-use-owned');
        expect(shown(), '2345');
        await expectSaved();

        Future<void> select(String name, String key) async {
          final search = find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is OpenItemSearch && w.hint == 'Find currency or reward',
            ),
            matching: find.byType(EditableText),
          );
          await t.enterText(search, name);
          await settle();
          await click(key);
        }

        await select('Resplendent Shakatu', 'wallet-1000243');
        await t.enterText(coins, '48');
        await settle();
        await select('Rare Shakatu', 'wallet-shakatu-2027');
        expect(shown(), '0');
        await t.enterText(coins, '10');
        await settle();
        final wind = find.byKey(
          const ValueKey('reward-wallet-shakatu-2027-16711'),
        );
        expect(
          find.descendant(
            of: wind,
            matching: find.text('Check Manage Currency'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: wind, matching: find.text('2')),
          findsNothing,
        );
        await select('Resplendent Shakatu', 'wallet-1000243');
        expect(shown(), '48');
        expect(find.text("[Event] Resplendent Shakatu's Seal"), findsWidgets);
        final controller = t
            .widget<MarketWorkspace>(find.byType(MarketWorkspace))
            .walletController!;
        await completeIo(controller.flush());
        expect((await t.runAsync(() => store.load()))!.owned, {
          'wallet-890061': 2345,
          'wallet-890062': 456,
          'wallet-1000243': 48,
          'wallet-shakatu-2027': 10,
        });
        await select('Plump Coelacanth', 'wallet-768923');
        await t.enterText(coins, '500');
        await settle();
        final crystal = find.byKey(
          const ValueKey('reward-wallet-768923-721096-25-7'),
        );
        expect(
          find.descendant(of: crystal, matching: find.text('21')),
          findsOneWidget,
        );
        t.view.physicalSize = const Size(1170, 900);
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        await settle();
        expect(
          find.descendant(
            of: crystal,
            matching: find.text('Up to 3 per family'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: crystal,
            matching: find.textContaining('21 total'),
          ),
          findsOneWidget,
        );
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await completeIo(market.close().then((_) => h.dispose()));
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_LOCAL_BETA') ||
        !const bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL') ||
        !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW'),
  );
}
