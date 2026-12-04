import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_choice_market.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../support/choice_market_transport.dart';
import 'planner_choice_market_test.dart' show settle;
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(() async {
    final win = Platform.environment['WINDIR']!;
    for (final entry in {
      'Segoe UI': ['$win/Fonts/segoeui.ttf', '$win/Fonts/seguisb.ttf'],
      'Georgia': ['$win/Fonts/georgia.ttf', '$win/Fonts/georgiab.ttf'],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final file in entry.value) {
        loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
      }
      await loader.load();
    }
  });
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Pepper artwork and prices ${spec.id} $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1800, 1300);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final base = const BundledCatalogParser().parse(
          File('assets/data/app-data.json').readAsStringSync(),
        );
        final catalog = CatalogSnapshot(
          sourceSha256: base.sourceSha256,
          sourceByteCount: base.sourceByteCount,
          alchemy: base.alchemy,
          processing: base.processing,
          supportingData: base.supportingData,
          collisions: base.collisions,
          cooking: ModeCatalog(
            mode: CraftMode.cooking,
            iconDataUris: base.cooking.iconDataUris,
            defaults: base.cooking.defaults,
            metadata: base.cooking.metadata,
            searchAliases: base.cooking.searchAliases,
            items: {
              ...base.cooking.items,
              'Pepper display': Recipe(
                name: 'Pepper display',
                type: 'simple_alchemy',
                baseOutput: 1,
                group: null,
                method: null,
                marketId: null,
                sourceNote: null,
                vendor: null,
                location: null,
                npcPrice: 0,
                qualityBase: null,
                qualityGrade: null,
                outputMinimum: null,
                outputMaximum: null,
                ingredients: [
                  Ingredient(
                    name: 'Pepper',
                    quantity: 1,
                    options: [],
                    substituteGroup: null,
                    substituteRatios: {},
                  ),
                ],
              ),
            },
          ),
        );
        final app = fixture.controller(
          catalog,
          CraftMode.cooking,
          'Pepper display',
          4,
        );
        final mode = app.active;
        mode.setPricesVisible(true);
        mode.replaceMarketValues(
          prices: {
            'Pepper': 5100,
            'High-Quality Pepper': 2000,
            'Special Pepper': 14100,
          },
          stock: {
            'Pepper': 0,
            'High-Quality Pepper': 31964,
            'Special Pepper': 1831,
          },
          unlistedItemNames: const [],
          fetchedAt: DateTime.now().millisecondsSinceEpoch,
          region: 'eu',
        );
        final transport = ChoiceMarketTransport();
        transport.values['7323'] = (
          price: 2000,
          stock: 31964,
          preorders: 39881,
        );
        final broker = SharedMarketRepository(
          transport: transport,
          requestSpacing: Duration.zero,
        );
        await tester.pumpWidget(
          AppOverlayCoordinatorHost(
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: spec.materialTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: ThemeSpecScope(
                spec: spec,
                child: PlannerChoiceMarketScope(
                  repository: broker,
                  child: Scaffold(
                    body: RepaintBoundary(
                      key: const ValueKey('capture'),
                      child: PlannerView(
                        controller: mode,
                        externalActions: PlannerExternalActions(
                          openRecipeBook: (_) {},
                          copyName: (_) async {},
                          checkPrices: (_) async =>
                              throw StateError('No external market'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await settle(tester, broker);
        await tester.pumpAndSettle();
        final row = find.byKey(const ValueKey('need:High-Quality Pepper'));
        expect(row, findsOneWidget);
        expect(
          find.descendant(
            of: row,
            matching: find.byIcon(Icons.broken_image_outlined),
          ),
          findsNothing,
        );
        expect(mode.plan.value.missing.single.market.total, 8000);
        final each = find.byKey(
          const ValueKey('planner-need-price:High-Quality Pepper:each'),
        );
        final total = find.byKey(
          const ValueKey('planner-need-price:High-Quality Pepper:Total'),
        );
        expect(each, findsOneWidget);
        expect(total, findsOneWidget);
        expect(
          tester.getRect(each).center.dy,
          closeTo(tester.getRect(total).center.dy, 1),
        );
        expect(
          tester.getRect(total).left - tester.getRect(each).right,
          greaterThanOrEqualTo(13),
        );
        expect(tester.takeException(), isNull);
        final out = Platform.environment['BSL_PEPPER_CAPTURE'];
        if (out != null) {
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          for (final element in find.byType(Image).evaluate()) {
            await tester.runAsync(
              () => precacheImage((element.widget as Image).image, element),
            );
          }
          await tester.pumpAndSettle();
          final bounds = tester.getRect(row).inflate(5);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await tester.runAsync(() async {
            // ignore: invalid_use_of_protected_member
            final image = await (boundary.layer! as OffsetLayer).toImage(
              bounds,
              pixelRatio: 1,
            );
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await Directory(out).create(recursive: true);
            await File(
              '$out/pepper-${spec.id}-$scale.png',
            ).writeAsBytes(bytes.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await broker.close();
          await app.dispose();
        });
      });
    }
  }
}
