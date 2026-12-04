import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunity_silver_amount.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_choice_market.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_review_panels.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/choice_market_transport.dart';
import 'planner_choice_market_test.dart' show settle;
import 'planner_review_projection_test.dart' as projection;

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': [
        'C:/Windows/Fonts/segoeui.ttf',
        'C:/Windows/Fonts/seguisb.ttf',
      ],
      'Georgia': [
        'C:/Windows/Fonts/georgia.ttf',
        'C:/Windows/Fonts/georgiab.ttf',
      ],
      'Roboto': [
        'D:/Tools/flutter/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      ],
      'MaterialIcons': [
        'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ],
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
      for (final viewport in [1600.0, 660.0]) {
        testWidgets('substitute alignment ${spec.id} $scale $viewport', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(viewport, 1100);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final catalog = const BundledCatalogParser().parse(
            File('assets/data/app-data.json').readAsStringSync(),
          );
          final app = projection.controller(
            catalog,
            CraftMode.alchemy,
            'Elixir of Wings',
            10000,
          );
          final mode = app.active;
          final ingredient = mode.recipes['Elixir of Wings']!.ingredients
              .firstWhere((i) => i.options.contains('Troll Blood'));
          mode.selectSubstitute(
            parentName: 'Elixir of Wings',
            ingredient: ingredient,
            selection: 'Troll Blood',
          );
          mode.commitInventory('Troll Blood', '223');
          mode.commitInventory('Lion Blood', '1900');
          mode.commitInventory('Bear Blood', '4400');
          mode.commitInventory('Ogre Blood', '26');
          mode.commitInventory('Yak Blood', '90000');
          mode.setIgnoreOwnedIngredients(false);
          final transport = ChoiceMarketTransport();
          final names = [
            'Troll Blood',
            'Lion Blood',
            'Bear Blood',
            'Ogre Blood',
            'Yak Blood',
          ];
          final stocks = [10000, 0, 1609, 0, 57132];
          final orders = [8419, 9447, 0, 30754, 5000];
          for (var i = 0; i < names.length; i++) {
            final id = choiceMarketIdentity(
              mode,
              names[i],
              acrossModes: true,
            ).marketId!;
            transport.values[id] = (
              price: 24700 + i * 1000,
              stock: stocks[i],
              preorders: orders[i],
            );
          }
          final broker = SharedMarketRepository(
            transport: transport,
            requestSpacing: Duration.zero,
          );
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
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
                    backgroundColor: spec.palette.surfaceInset,
                    body: Padding(
                      padding: const EdgeInsets.all(30),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: PlannerOwnedChoices(
                          controller: mode,
                          parentName: 'Elixir of Wings',
                          ingredient: ingredient,
                          options: names,
                          selected: 'Troll Blood',
                          anchorBuilder: (context, toggle, open) => TextButton(
                            onPressed: toggle,
                            child: const Text('Substitutes'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Substitutes'));
          await settle(tester, broker);
          await tester.pumpAndSettle();
          for (final element in find.byType(Image).evaluate()) {
            await tester.runAsync(
              () => precacheImage((element.widget as Image).image, element),
            );
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final panel = find.byKey(
            const ValueKey('planner-owned-choices-panel'),
          );
          expect(panel, findsOneWidget);
          expect(tester.getRect(panel).right, lessThanOrEqualTo(viewport));
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find
                .ancestor(of: panel, matching: find.byType(RepaintBoundary))
                .first,
          );
          final stage =
              Platform.environment['BSL_ALIGNMENT_STAGE'] ?? 'suggested';
          if (stage == 'suggested') {
            final inventoryCenter = tester.getCenter(find.text('Inventory')).dx;
            final marketCenter = tester.getCenter(find.text('Market')).dx;
            expect(find.text('NPC'), findsNothing);
            final costs = <Rect>[];
            final missing = <Rect>[];
            for (final name in names) {
              final row = find.byKey(ValueKey('planner-owned-option:$name'));
              final inventory = find.descendant(
                of: row,
                matching: find.byType(InventoryCountBadge),
              );
              expect(
                tester.getCenter(inventory).dx,
                closeTo(inventoryCenter, 1),
              );
              final stock = find
                  .descendant(of: row, matching: find.byType(MarketCountBadges))
                  .last;
              final badge = tester.widget<MarketCountBadges>(stock);
              expect(
                tester.getTopLeft(stock).dx + badge.stockColumnWidth! / 2,
                closeTo(marketCenter, 1),
              );
            }
            for (final name in names) {
              final row = find.byKey(ValueKey('planner-owned-option:$name'));
              final price = find.descendant(
                of: row,
                matching: find.byType(OpportunitySilverAmount),
              );
              costs.add(tester.getRect(price));
              final shortage = find.byKey(ValueKey('choice-missing:$name'));
              missing.add(tester.getRect(shortage));
              expect(
                tester.getCenter(price).dy,
                closeTo(tester.getCenter(shortage).dy, 1),
              );
              expect(
                tester.getRect(price).left - tester.getRect(shortage).right,
                greaterThanOrEqualTo(11),
              );
            }
            for (var i = 0; i < costs.length; i++) {
              expect(
                costs[i].left,
                closeTo(costs.first.left, 1),
                reason: 'Silver column must not move with Missing count',
              );
              expect(missing[i].left, closeTo(missing.first.left, 1));
            }
            expect(find.byType(MissingCountBadge), findsNWidgets(names.length));
            expect(find.byType(Tooltip), findsNothing);
          }
          final out = Platform.environment['BSL_ALIGNMENT_CAPTURE'];
          if (out != null) {
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1.5);
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!.buffer.asUint8List();
              await File(
                '$out/$stage-${spec.id}-$scale-$viewport.png',
              ).writeAsBytes(bytes);
              image.dispose();
            });
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await broker.close();
          await app.dispose();
        });
      }
    }
  }
}
