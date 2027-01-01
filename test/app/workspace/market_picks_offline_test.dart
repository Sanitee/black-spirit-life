import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/daily_market_snapshot.dart';
import 'package:bdo_craft_planner_flutter/data/market/market_activity_archive.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

// Check the labels on the desktop controls themselves. QuietIconButton and
// TooltipVisibility intentionally suppress the stock Flutter Tooltip.
Finder control(Pattern label) => find.byWidgetPredicate((w) {
  final text = w is PopupMenuButton
      ? w.tooltip
      : w is QuietIconButton
      ? w.tooltip
      : null;
  return text != null &&
      (label is RegExp ? label.hasMatch(text) : label == text);
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows &&
      Platform.environment.containsKey('BSL_PICKS_LOADING_CAPTURE')) {
    setUpAll(loadNativePreviewFonts);
  }
  setUp(() => rootBundle.evict('assets/market-category/categories.json'));
  for (final (withSnapshot, finishedItemOnly) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      finishedItemOnly
          ? 'a finished item held on its own only requests its own price'
          : 'an unavailable market finishes with daily fallback: $withSnapshot',
      (tester) async {
        configureApplicationTestSurface(tester, const Size(1300, 850));
        final harness = (await tester.runAsync(ApplicationTestHarness.create))!;
        final app = harness.bundle.controller;
        final catalog = CatalogRepository.cached(harness.bundle.catalog);
        final kitchen = app.active.applyReviewedInventoryScreenshotToLocation(
          locationName: 'Test kitchen',
          quantities: finishedItemOnly
              ? {'Blessed Soul Fragment': 1}
              : {
                  'Wheat': 1200,
                  'Milk': 500,
                  'Flax': 2000,
                  'Sugar': 2,
                  'Mineral Water': 6,
                  'Leavening Agent': 2,
                },
        );
        final transport = _OfflineTransport();
        final feed = _DailyFixture(
          withSnapshot,
          catalog.bundledMarketId('Beer')!,
          catalog.bundledMarketId('Milk')!,
        );
        final initialRead = Completer<void>();
        if (withSnapshot) feed.hold = initialRead.future;
        var now = DateTime.now().toUtc();
        final repo = SharedMarketRepository(
          utcNow: () => now,
          transport: transport,
          requestSpacing: Duration.zero,
          quoteBatchSize: 200,
        );
        PlannerTargetRequest? chosenRecipe;
        PlannerMapLookupRequest? chosenSource;
        final actions = PlannerExternalActions(
          openRecipeBook: (_) {},
          copyName: (_) async {},
          checkPrices: (_) => throw UnimplementedError(),
          resolveMapLookup: (name) async => PlannerMapLookupAvailability(
            materialName: name,
            hasNpcVendors: name == 'Sugar',
            npcVendorCount: name == 'Sugar' ? 1 : 0,
          ),
          openMapLookup: (request) => chosenSource = request,
          openPlannerTarget: (request) => chosenRecipe = request,
        );
        const theme = SakuraNightGardenSpec.theme;
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              theme: theme.materialTheme(),
              builder: (_, child) =>
                  RepaintBoundary(key: boundary, child: child!),
              home: Scaffold(
                body: MarketWorkspace(
                  app: app,
                  catalog: catalog,
                  market: repo,
                  active: true,
                  itemActions: actions,
                  activityArchive: _OfflineHistory(),
                  dailyFeed: feed,
                ),
              ),
            ),
          ),
        );
        Future<void> frame() async {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
        }

        for (var i = 0; i < 30; i++) {
          await frame();
        }
        final before = transport.bookCount;
        final browseQuotes = Set.of(transport.quoteIds);
        transport.quoteIds.clear();
        await tester.tap(find.widgetWithText(TextButton, 'Market picks'));
        if (withSnapshot) {
          await frame();
          final loading = find.byKey(const ValueKey('market-picks-loading'));
          expect(loading, findsOneWidget);
          expect(
            find.descendant(
              of: loading,
              matching: find.byKey(const ValueKey('market-spirit-stage')),
            ),
            findsOneWidget,
          );
          for (var i = 0; i < 250 && feed.calls == 0; i++) {
            await frame();
          }
          expect(feed.calls, 1);
          String currentScene() {
            final image = tester.widget<Image>(
              find.descendant(of: loading, matching: find.byType(Image)),
            );
            return (image.image as AssetImage).assetName;
          }

          expect(currentScene(), 'assets/scenes/market-smoke-rest.webp');
          final readsBeforeSwitch = feed.calls;
          await tester.tap(control('Loading animation'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.tap(control('Preview Blossom chase'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          final previewAsset =
              tester
                      .widget<Image>(
                        find.descendant(
                          of: find.byType(Dialog),
                          matching: find.byType(Image),
                        ),
                      )
                      .image
                  as AssetImage;
          // The harness requests reduced motion, including in previews.
          expect(
            previewAsset.assetName,
            'assets/scenes/market-courier-rest.webp',
          );
          expect(
            app.documentSnapshot.marketLoadingSpirit,
            MarketLoadingSpirit.smoke,
          );
          expect(feed.calls, readsBeforeSwitch);
          await tester.tap(control('Close preview'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(Dialog), findsNothing);
          expect(currentScene(), 'assets/scenes/market-smoke-rest.webp');
          await tester.tap(control('Loading animation'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            find.descendant(
              of: find.widgetWithText(MenuItemButton, 'Smoke Spirit'),
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );
          await tester.tap(
            find.widgetWithText(MenuItemButton, 'Blossom chase'),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            app.documentSnapshot.marketLoadingSpirit,
            MarketLoadingSpirit.blossom,
          );
          expect(feed.calls, readsBeforeSwitch);
          expect(currentScene(), 'assets/scenes/market-courier-rest.webp');
          final paintedSpirit = find.descendant(
            of: loading,
            matching: find.byWidgetPredicate(
              (widget) => widget is RawImage && widget.image != null,
            ),
          );
          for (var i = 0; i < 250 && paintedSpirit.evaluate().isEmpty; i++) {
            await frame();
          }
          expect(paintedSpirit, findsOneWidget);
          await tester.pump();
          expect(find.text('Worth crafting'), findsNothing);
          final screenshot = Platform.environment['BSL_PICKS_LOADING_CAPTURE'];
          if (screenshot != null) {
            final layer =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await layer.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(screenshot).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          initialRead.complete();
        }
        for (
          var i = 0;
          i < 1000 && control(RegExp(r'^Refresh picks')).evaluate().isEmpty;
          i++
        ) {
          await frame();
        }
        expect(
          control(RegExp(r'^Refresh picks')),
          findsOneWidget,
          reason:
              'Observer saw ${transport.bookCount} book requests. Screen: ${tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).whereType<String>().take(24).join(' / ')}',
        );
        expect(
          withSnapshot
              ? control(RegExp('GitHub prices ·'))
              : finishedItemOnly
              ? find.text('Market unavailable. Try refreshing in a moment.')
              : find.textContaining('Shared prices unavailable'),
          findsOneWidget,
        );
        if (withSnapshot) {
          final refresh = control(RegExp(r'^Refresh picks'));
          final milk = find.byKey(const PageStorageKey('pick-sell-Milk'));
          final beer = find.byKey(const PageStorageKey('pick-sell-Beer'));
          Future<void> waitForPlan() async {
            await frame();
            for (var i = 0; i < 300 && refresh.evaluate().isEmpty; i++) {
              await frame();
            }
            expect(refresh, findsOneWidget);
          }

          final reads = (feed.calls, transport.calls);
          final refreshTooltip = find
              .descendant(
                of: find.byKey(const ValueKey('market-picks-refresh')),
                matching: find.byType(Tooltip),
              )
              .first;
          final oldTooltip = tester.widget<Tooltip>(refreshTooltip).message;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: false);
          await tester.pump();
          for (final (spirit, asset) in [
            (MarketLoadingSpirit.smoke, 'market-smoke'),
            (MarketLoadingSpirit.blossom, 'market-courier'),
          ]) {
            app.updateDocument(
              (doc) => doc.copyWith(marketLoadingSpirit: spirit),
            );
            expect(milk, findsOneWidget);
            await tester.tap(refresh);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Recalculate picks'));
            await tester.pump();
            final loading = find.byKey(const ValueKey('market-picks-loading'));
            final loop = find.descendant(
              of: loading,
              matching: find.byKey(ValueKey('assets/scenes/$asset.webp')),
            );
            expect(loop, findsOneWidget);
            expect(find.text('Recalculating picks…'), findsOneWidget);
            expect(milk, findsNothing);
            final frameImage = find.descendant(
              of: loop,
              matching: find.byWidgetPredicate(
                (widget) => widget is RawImage && widget.image != null,
              ),
            );
            // Keep the frame clock still until the loop has decoded its first frame.
            for (var i = 0; i < 250 && frameImage.evaluate().isEmpty; i++) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 4)),
              );
              await tester.pump();
            }
            expect(frameImage, findsOneWidget);
            await tester.pump(const Duration(milliseconds: 350));
            expect(loop, findsOneWidget);
            await waitForPlan();
            expect(loading, findsNothing);
            expect(find.textContaining('Picks recalculated'), findsOneWidget);
            expect(tester.widget<Tooltip>(refreshTooltip).message, oldTooltip);
            expect(milk, findsOneWidget);
            expect((feed.calls, transport.calls), reads);
          }
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          await tester.pump();

          void setQuantity(String name, int count) =>
              app.active.setInventoryStorageQuantity(
                locationId: kitchen,
                itemName: name,
                text: '$count',
              );
          setQuantity('Milk', 230);
          await tester.pump();
          setQuantity('Milk', 31);
          await waitForPlan();
          expect(
            find.descendant(of: milk, matching: find.text('×31')),
            findsOneWidget,
          );
          // A newly owned item can open additional routes in the regional file.
          setQuantity('Beer', 3);
          await waitForPlan();
          expect(
            find.descendant(of: beer, matching: find.text('×3')),
            findsOneWidget,
          );
          setQuantity('Beer', 0);
          setQuantity('Milk', 500);
          await waitForPlan();
          expect(beer, findsNothing);
          expect((feed.calls, transport.calls), reads);
          final idleReads = (feed.calls, transport.bookCount);
          await tester.tap(control('Loading animation'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.widgetWithText(MenuItemButton, 'Blossom chase'),
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );
          await tester.tap(control('Preview Smoke Spirit'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byKey(
                const ValueKey('assets/scenes/market-smoke-rest.webp'),
              ),
            ),
            findsOneWidget,
          );
          await tester.tap(control('Close preview'));
          await tester.pumpAndSettle();
          expect(
            app.documentSnapshot.marketLoadingSpirit,
            MarketLoadingSpirit.blossom,
          );
          expect((feed.calls, transport.bookCount), idleReads);
          expect(find.textContaining('GitHub prices ·'), findsNothing);
          expect(
            find.byKey(const PageStorageKey('pick-sell-Wheat')),
            findsOneWidget,
          );
          expect(find.text('Sell as is'), findsOneWidget);
          expect(find.text('Sell surplus'), findsOneWidget);
          final wheatSale = find.byKey(const PageStorageKey('pick-sell-Wheat'));
          expect(
            find.descendant(
              of: wheatSale,
              matching: find.textContaining('for crafting'),
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Sell surplus'));
          await tester.pump();
          expect(wheatSale, findsNothing);
          expect(
            find.byKey(const PageStorageKey('pick-sell-Milk')),
            findsOneWidget,
          );
          await tester.tap(
            find.descendant(
              of: find.byKey(const PageStorageKey('pick-craft-Beer')),
              matching: find.byIcon(Icons.expand_more),
            ),
          );
          await tester.pumpAndSettle();
          final panel = find.byKey(const ValueKey('market-pick-details'));
          expect(panel, findsOneWidget);
          final ingredients = tester
              .widgetList<Text>(
                find.descendant(of: panel, matching: find.byType(Text)),
              )
              .where((w) => w.textSpan?.toPlainText().contains('  ×') ?? false)
              .toList();
          expect(ingredients.length, greaterThanOrEqualTo(4));
          final positions = ingredients
              .map((w) => tester.getTopLeft(find.byWidget(w)))
              .toList();
          for (var i = 1; i < positions.length; i++) {
            expect(positions[i].dy, greaterThan(positions[i - 1].dy));
            expect(positions[i].dx, closeTo(positions.first.dx, 1));
          }
          Finder iconIn(Finder parent) =>
              find.descendant(of: parent, matching: find.byType(ItemIconFrame));
          final beerIcon = iconIn(
            find.byKey(const ValueKey('market-pick-detail-Beer')),
          );
          expect(tester.getSize(beerIcon), const Size.square(64));
          await tester.tap(beerIcon, buttons: kSecondaryMouseButton);
          await tester.pumpAndSettle();
          expect(find.text('Show NPC vendors'), findsNothing);
          await tester.tap(find.text('Set planner target'));
          await tester.pumpAndSettle();
          expect(chosenRecipe?.exactName, 'Beer');
          expect(chosenRecipe?.mode.name, 'cooking');
          final sugarIcon = iconIn(
            find.byKey(const ValueKey('market-pick-material-Use-Sugar')),
          );
          expect(tester.getSize(sugarIcon), const Size.square(42));
          await tester.ensureVisible(sugarIcon);
          await tester.tap(sugarIcon, buttons: kSecondaryMouseButton);
          await tester.pumpAndSettle();
          expect(find.text('Set planner target'), findsNothing);
          await tester.tap(find.text('Show NPC vendors'));
          await tester.pumpAndSettle();
          expect(chosenSource?.materialName, 'Sugar');
          expect(chosenSource?.source, PlannerMapLookupSource.npcVendors);
          await tester.ensureVisible(control('Close details'));
          await tester.tap(control('Close details'));
          await tester.pump();
        }
        expect(transport.bookCount, before);
        if (!finishedItemOnly) {
          expect(transport.quoteIds, isEmpty);
          expect(feed.calls, greaterThan(0));
          await tester.tap(find.byKey(const ValueKey('market-picks-refresh')));
          await tester.pumpAndSettle();
          expect(find.text('Check live market'), findsOneWidget);
          await tester.tap(find.text('Refresh from GitHub'));
          for (var i = 0; i < 1000 && feed.forced == 0; i++) {
            await frame();
          }
          expect(feed.forced, 1);
          final receipt = find.textContaining(
            withSnapshot ? 'GitHub prices applied' : 'No GitHub prices applied',
          );
          for (var i = 0; i < 250 && receipt.evaluate().isEmpty; i++) {
            await frame();
          }
          expect(receipt, findsOneWidget);
          expect(transport.quoteIds, isEmpty);
        }
        if (finishedItemOnly) {
          expect(feed.calls, 0);
          final id = catalog.bundledMarketId('Blessed Soul Fragment')!;
          expect(transport.quoteIds, {if (!browseQuotes.contains(id)) id});
        }
        final region = app.active.state.value.market.region.toLowerCase();
        final other = region == 'eu' ? 'na' : 'eu';
        await tester.tap(find.byKey(ValueKey('market-region:$other')));
        for (var i = 0; i < 1000; i++) {
          await frame();
          if (control(RegExp(r'^Refresh picks')).evaluate().isNotEmpty) {
            break;
          }
        }
        expect(control(RegExp(r'^Refresh picks')), findsOneWidget);
        final regionalReads = transport.calls;
        await tester.tap(find.byKey(ValueKey('market-region:$region')));
        for (var i = 0; i < 12; i++) {
          await frame();
        }
        expect(transport.calls, regionalReads);
        expect(control(RegExp(r'^Refresh picks')), findsOneWidget);
        await tester.tap(control(RegExp(r'^Refresh picks')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Check live market'));
        for (var i = 0; i < 1000 && transport.calls == regionalReads; i++) {
          await frame();
        }
        expect(transport.calls, greaterThan(regionalReads));
        for (
          var i = 0;
          i < 1000 && control(RegExp(r'^Refresh picks')).evaluate().isEmpty;
          i++
        ) {
          await frame();
        }
        expect(control(RegExp(r'^Refresh picks')), findsOneWidget);
        final beforeHour = transport.calls, previousReads = feed.calls;
        now = now.add(const Duration(hours: 1, seconds: 1));
        await tester.pump(const Duration(hours: 1, seconds: 1));
        for (var i = 0; i < 10; i++) {
          await frame();
        }
        expect(feed.calls, previousReads);
        expect(transport.calls, beforeHour);
        await tester.tap(find.widgetWithText(TextButton, 'Browse'));
        await frame();
        final afterBrowse = transport.calls;
        await tester.tap(find.widgetWithText(TextButton, 'Market picks'));
        for (var i = 0; i < 10; i++) {
          await frame();
        }
        expect(feed.calls, previousReads);
        expect(transport.calls, afterBrowse);
        expect(
          find.byKey(const ValueKey('market-picks-loading')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        for (var i = 0; i < 8; i++) {
          await frame();
        }
        await tester.runAsync(() async {
          await repo.close();
          await harness.dispose();
        });
      },
    );
  }
}

final class _DailyFixture extends DailyMarketFeed {
  _DailyFixture(this.available, this.beerId, this.milkId);
  final String beerId, milkId;
  final bool available;
  int calls = 0, forced = 0;
  Future<void>? hold;
  @override
  Future<DailyMarketSnapshot?> read(
    String region,
    DateTime now, {
    bool force = false,
  }) async {
    calls++;
    if (hold != null) await hold;
    if (force) forced++;
    if (!available) return null;
    final at = now
        .toUtc()
        .subtract(const Duration(hours: 12))
        .millisecondsSinceEpoch;
    final day =
        now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final bytes = Uint8List.fromList(
      gzip.encode(
        utf8.encode(
          jsonEncode({
            'version': 1,
            'region': region,
            'items': {
              beerId: [
                at,
                200000,
                [
                  [200000, 0, 8],
                ],
              ],
              milkId: [
                at,
                20000,
                [
                  [20000, 0, 500],
                ],
              ],
              '7001': [
                at,
                2500,
                [
                  [3000, 0, 1250],
                ],
              ],
            },
            'totals': {
              beerId: {for (var i = 0; i < 9; i++) '${day - 8 + i}': i * 8},
              milkId: {for (var i = 0; i < 9; i++) '${day - 8 + i}': i * 500},
              '7001': {for (var i = 0; i < 9; i++) '${day - 8 + i}': i * 2000},
            },
          }),
        ),
      ),
    );
    return decodeDailyMarketSnapshot(bytes, region, now);
  }
}

final class _OfflineTransport implements OpportunityMarketTransport {
  int bookCount = 0, calls = 0;
  final quoteIds = <String>{};
  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async {
    calls++;
    if (uri.path.endsWith('GetWorldMarketSearchList')) {
      final request = jsonDecode(body) as Map<String, Object?>;
      quoteIds.addAll((request['searchResult'] as String).split(','));
    } else if (uri.path.endsWith('GetWorldMarketSubList')) {
      final request = jsonDecode(body) as Map<String, Object?>;
      quoteIds.add(request['mainKey'].toString());
    }
    if (uri.path.endsWith('GetBiddingInfoList')) bookCount++;
    return OpportunityHttpResponse(statusCode: 400, bytes: Uint8List(0));
  }

  @override
  void close() {}
}

final class _OfflineHistory extends MarketActivityArchive {
  @override
  Future<Map<SharedMarketKey, List<MarketActivitySample>>> fetch(
    Set<SharedMarketKey> keys,
    MarketCancellationToken token, {
    MarketActivityConnection? connection,
  }) async => {};
}
