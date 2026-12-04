import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_choice_market.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_controller.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book_item_info_view.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

import '../../support/choice_market_transport.dart';
import '../planner/planner_choice_market_test.dart' show settle;
import '../planner/planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(() async {
    for (final entry in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Georgia': 'C:/Windows/Fonts/georgia.ttf',
      'MaterialIcons':
          'D:/Tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(
        File(entry.value).readAsBytes().then(ByteData.sublistView),
      );
      await loader.load();
    }
  });
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'long reference retains scrolling, actions and live badges ${spec.id} $scale',
        (tester) async {
          final size = Size(scale == 1 ? 1400 : 720, 1000);
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final catalog = const BundledCatalogParser().parse(
            File('assets/data/app-data.json').readAsStringSync(),
          );
          final app = fixture.controller(
            catalog,
            CraftMode.processing,
            'Magical Shard',
            2000,
          );
          final book = RecipeBookController(
            modeController: app.active,
            catalogRepository: CatalogRepository.cached(catalog),
            callingContext: RecipeBookCallingContext.planner,
            allowedTargets: app.active.craftableNames,
          );
          final transport = ChoiceMarketTransport()..hold = Completer<void>();
          final broker = SharedMarketRepository(
            transport: transport,
            requestSpacing: Duration.zero,
          );
          final before = app.documentSnapshot.toJson();
          Widget host(String name, CraftMode mode) => MaterialApp(
            theme: spec.materialTheme(),
            home: ThemeSpecScope(
              spec: spec,
              child: PlannerChoiceMarketScope(
                repository: broker,
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Scaffold(
                    body: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ItemReferenceCard(
                          controller: book,
                          mode: mode,
                          name: name,
                          info: book.itemInfoFor(name, mode: mode)!,
                          maxWidth: size.width - 48,
                          spec: spec,
                          onClose: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          try {
            await tester.pumpWidget(
              host('Magical Shard', CraftMode.processing),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('attached-reference-tab:used')),
            );
            await tester.pumpAndSettle();
            expect(find.text("Ah'krad Crystal"), findsOneWidget);
            final rect = tester.getRect(find.byType(ItemReferenceCard));
            expect(rect.right, lessThanOrEqualTo(size.width));
            expect(rect.bottom, lessThanOrEqualTo(size.height));
            final formulas = find.byWidgetPredicate(
              (widget) =>
                  widget.key is ValueKey<String> &&
                  (widget.key as ValueKey<String>).value.startsWith(
                    'recipe-book-item-info-formula:',
                  ),
            );
            expect(formulas.evaluate().length, inExclusiveRange(0, 20));
            final scrollable = find
                .descendant(
                  of: find.byType(ItemReferenceCard),
                  matching: find.byType(Scrollable),
                )
                .first;
            final position = tester.state<ScrollableState>(scrollable).position;
            await tester.sendEventToBinding(
              PointerScrollEvent(
                viewId: tester.view.viewId,
                kind: PointerDeviceKind.mouse,
                position: tester.getRect(scrollable).center,
                scrollDelta: const Offset(0, 120),
              ),
            );
            var previous = position.pixels;
            for (var frame = 0; frame < 70; frame++) {
              await tester.pump(const Duration(milliseconds: 8));
              expect(position.pixels, greaterThanOrEqualTo(previous - .01));
              expect(tester.getRect(find.byType(ItemReferenceCard)), rect);
              previous = position.pixels;
            }
            final saved = position.pixels;
            await tester.tap(
              find.byKey(const ValueKey('attached-reference-tab:recipe')),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('attached-reference-tab:used')),
            );
            await tester.pumpAndSettle();
            expect(position.pixels, closeTo(saved, .01));
            transport.hold!.complete();
            await settle(tester, broker);
            await tester.pumpAndSettle();
            expect(
              tester
                  .widgetList<MarketCountBadges>(find.byType(MarketCountBadges))
                  .any((badge) => badge.stock == 12594),
              isTrue,
            );
            expect(app.documentSnapshot.toJson(), before);
            await tester.pumpWidget(host('Beer', CraftMode.cooking));
            await tester.pumpAndSettle();
            expect(find.text("Ah'krad Crystal"), findsNothing);
            expect(find.text('Beer'), findsWidgets);
            expect(tester.takeException(), isNull);
          } finally {
            if (!transport.hold!.isCompleted) transport.hold!.complete();
            await tester.pumpWidget(const SizedBox());
            await broker.close();
            book.dispose();
            await app.dispose();
          }
        },
      );
    }
  }
}
