import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_choice_market.dart';
import 'package:bdo_craft_planner_flutter/features/shared/availability_game_icon.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart'
    show studioTrial;
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_scenery.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/choice_market_transport.dart';
import '../../support/native_preview_fonts.dart';
import 'planner_choice_market_test.dart' show settle;
import 'planner_review_projection_test.dart' as projection;
import 'planner_test_fixture.dart' show setPlannerTestSize;

const _target = 'JIN Dawn Crystal - Damage Reduction';
const _essence = 'Essence of Dawn - Damage Reduction';
const _id = '15270';
const _capture = ValueKey('planner-target-capture');
final _folder = Platform.environment['BSL_PLANNER_TARGET_CAPTURE'];
final _badges = find.descendant(
  of: find.byKey(const ValueKey('planner-target-market:$_target')),
  matching: find.byType(MarketCountBadges),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CatalogSnapshot catalog;
  setUpAll(() async {
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
    if (_folder != null && Platform.isWindows) {
      await loadNativePreviewFonts();
      await (FontLoader(
        'BSLProcessing',
      )..addFont(rootBundle.load('assets/fonts/processing.otf'))).load();
    }
  });

  testWidgets(
    'Check Prices includes intermediate processing and follows its region',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1216, 850));
      final app = projection.controller(
        catalog,
        CraftMode.processing,
        _target,
        1,
      );
      addTearDown(app.dispose);
      final mode = app.active;
      final transport = ChoiceMarketTransport()
        ..values[_id] = (price: 16800000000, stock: 37, preorders: 119)
        ..values['820982'] = (price: 49500000, stock: 1122, preorders: 448);
      final market = SharedMarketRepository(
        transport: transport,
        requestSpacing: Duration.zero,
      );
      addTearDown(market.close);
      await tester.pumpWidget(_planner(mode, market));
      await tester.pumpAndSettle();
      expect(transport.requests, isEmpty);
      expect(_badges, findsNothing);
      expect(
        mode.plan.value.steps.map((step) => step.name),
        contains('Magical Shard'),
      );
      await tester.tap(find.byKey(PlannerActionKeys.p15));
      await settle(tester, market);
      await tester.pumpAndSettle();
      final requests = transport.requests.where((r) => r.ids.contains(_id));
      if (!studioTrial) {
        expect(_badges, findsNothing);
        expect(requests, isEmpty);
        return;
      }
      expect(requests.where((r) => r.book), hasLength(1));
      expect(requests.where((r) => !r.book), hasLength(1));
      expect(
        find.byKey(const ValueKey('planner-target-market:Magical Shard')),
        findsOneWidget,
      );
      expect(
        mode.plan.value.missing.map((row) => row.name),
        isNot(contains(_target)),
      );
      MarketCountBadges counts() => tester.widget<MarketCountBadges>(_badges);
      expect(counts().stock, 37);
      expect(counts().preorders, 119);
      expect(
        tester
            .widgetList<AvailabilityGameIcon>(
              find.descendant(
                of: _badges,
                matching: find.byType(AvailabilityGameIcon),
              ),
            )
            .map((icon) => icon.artwork),
        [AvailabilityArtwork.stock, AvailabilityArtwork.preorders],
      );
      expect(
        mode.completeStep(
          mode.plan.value.steps.firstWhere((s) => s.name == 'Magical Shard'),
        ),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(_badges).dy,
        closeTo(tester.getCenter(find.text('Heating')).dy, 1),
      );
      await _save(tester, 'target-eu');

      transport.values[_id] = (price: 16500000000, stock: 0, preorders: 734);
      final waiting = transport.hold = Completer<void>();
      await tester.tap(find.byKey(const ValueKey('market-region:na')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(counts().stock, isNull);
      expect(counts().preorders, isNull);
      expect(find.text('Orders 119'), findsNothing);
      waiting.complete();
      await settle(tester, market);
      await tester.pumpAndSettle();
      expect(counts().stock, 0);
      expect(counts().preorders, 734);
      expect(requests.last.region, 'na');
      await _save(tester, 'target-na');

      await tester.tap(find.byKey(const ValueKey('market-region:eu')));
      await settle(tester, market);
      expect(counts().stock, 37);
      expect(counts().preorders, 119);
      expect(requests.where((r) => r.region == 'eu'), hasLength(2));
      await tester.tap(find.byKey(PlannerActionKeys.p16));
      await tester.pumpAndSettle();
      expect(_badges, findsNothing);
      await _save(tester, 'target-hidden');
      expect(tester.takeException(), isNull);
    },
  );

  if (studioTrial) {
    for (final (craft, target, names) in [
      (
        CraftMode.alchemy,
        '[Party] Harmony Draught - Edania',
        ['Pure Powder Reagent', 'Clear Liquid Reagent', "Clown's Blood"],
      ),
      (CraftMode.cooking, 'Milk Tea', ['Tea With Fine Scent', 'Milk Tea']),
    ]) {
      testWidgets('Each marketable step has its own badges for $target', (
        tester,
      ) async {
        await setPlannerTestSize(tester, const Size(1295, 940));
        final app = projection.controller(catalog, craft, target, 100);
        addTearDown(app.dispose);
        final mode = app.active;
        mode.setIgnoreOwnedIngredients(true);
        final transport = ChoiceMarketTransport();
        final market = SharedMarketRepository(
          transport: transport,
          requestSpacing: Duration.zero,
        );
        addTearDown(market.close);
        final items = <String, String>{};
        for (final (i, name) in names.indexed) {
          expect(mode.plan.value.steps.map((s) => s.name), contains(name));
          final id = choiceMarketIdentity(
            mode,
            name,
            acrossModes: true,
          ).marketId!;
          items[name] = id;
          transport.values[id] = (
            price: 5000,
            stock: [1420, 0, 8720][i],
            preorders: [119, 74, 0][i],
          );
        }
        await tester.pumpWidget(_planner(mode, market));
        await tester.pumpAndSettle();
        expect(transport.requests, isEmpty);
        await tester.tap(find.byKey(PlannerActionKeys.p15));
        await settle(tester, market);
        await tester.pumpAndSettle();
        await _save(tester, craft.name);
        for (final entry in items.entries) {
          final badges = find.descendant(
            of: find.byKey(ValueKey('planner-target-market:${entry.key}')),
            matching: find.byType(MarketCountBadges),
          );
          expect(badges, findsOneWidget, reason: entry.key);
          final counts = tester.widget<MarketCountBadges>(badges);
          final quote = transport.values[entry.value]!;
          expect(counts.stock, quote.stock);
          expect(counts.preorders, quote.preorders);
        }
        await tester.tap(find.byKey(PlannerActionKeys.p16));
        await tester.pumpAndSettle();
        for (final name in names) {
          expect(
            find.byKey(ValueKey('planner-target-market:$name')),
            findsNothing,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets(
      'target counts wrap at large text and skip hidden and unlisted items',
      (tester) async {
        await setPlannerTestSize(tester, const Size(918, 756));
        final app = projection.controller(
          catalog,
          CraftMode.processing,
          _target,
          1,
        );
        addTearDown(app.dispose);
        final mode = app.active;
        mode.commitInventory('Magical Shard', '300');
        mode.showEstimatedInputs(
          {'Magical Shard': 'Magical Shard'},
          owned: {'Magical Shard': 0},
          source: 'Market Picks',
        );
        mode.setPricesVisible(true);
        final transport = ChoiceMarketTransport()
          ..values[_id] = (
            price: 16500000000,
            stock: 1234567,
            preorders: 98765,
          );
        final market = SharedMarketRepository(
          transport: transport,
          requestSpacing: Duration.zero,
        );
        addTearDown(market.close);
        final targetRequests = transport.requests.where(
          (r) => r.ids.contains(_id),
        );
        await tester.pumpWidget(
          _planner(mode, market, scale: 1.5, active: false),
        );
        await settle(tester, market);
        expect(targetRequests, isEmpty);
        await tester.pumpWidget(_planner(mode, market, scale: 1.5));
        await settle(tester, market);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('compare-planner-estimate')),
          findsOneWidget,
        );
        expect(find.text('1.234.567'), findsOneWidget);
        expect(find.text('Orders 98.765'), findsOneWidget);
        final title = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(PlannerActionKeys.row('P10', _target)),
            matching: find.byType(RichText),
          ),
        );
        expect(title.didExceedMaxLines, isFalse);
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey('planner-queue-heading:$_target')),
              )
              .contains(tester.getCenter(_badges)),
          isTrue,
        );
        await _save(tester, 'target-large-text');
        mode.commitAmount('4');
        await settle(tester, market);
        expect(targetRequests, hasLength(2));
        mode.replaceMarketValues(
          prices: const {},
          stock: const {},
          unlistedItemNames: const {_target},
          fetchedAt: 0,
        );
        await tester.pumpAndSettle();
        expect(_badges, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Widget _planner(
  ModeFeatureController mode,
  SharedMarketRepository market, {
  double scale = 1,
  bool active = true,
}) {
  final spec = WaterThemes.koiRain;
  return RepaintBoundary(
    key: _capture,
    child: AppOverlayCoordinatorHost(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: spec.materialTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: ThemeSpecScope(
          spec: spec,
          child: PlannerChoiceMarketScope(
            repository: market,
            child: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  WaterScenery(spec: spec, rail: false),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: TickerMode(
                      enabled: active,
                      child: PlannerView(
                        controller: mode,
                        externalActions: PlannerExternalActions(
                          openRecipeBook: (_) {},
                          copyName: (_) async {},
                          checkPrices: (request) async => PlannerMarketRefresh(
                            prices: const {_essence: 49500000},
                            stock: const {_essence: 1122},
                            unlistedItemNames: const {},
                            fetchedAt: DateTime.utc(
                              2026,
                              12,
                              21,
                              11,
                              53,
                            ).millisecondsSinceEpoch,
                            summary: '',
                            region:
                                request.controller.state.value.market.region,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _save(WidgetTester tester, String name) async {
  if (_folder == null) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final layer = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_capture),
  );
  await tester.runAsync(() async {
    final image = await layer.toImage();
    try {
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      await File(
        '$_folder/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
