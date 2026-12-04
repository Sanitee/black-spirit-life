import 'dart:io';
import 'dart:ui' as ui;
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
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
import '../../support/native_preview_fonts.dart';
import 'planner_choice_market_test.dart' show settle;
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('quiet substitutes in real Planner ${spec.id} $scale', (
        tester,
      ) async {
        const size = Size(1600, 1500);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final app = fixture.controller(
          catalog,
          CraftMode.alchemy,
          "Clown's Blood",
          300,
        );
        addTearDown(app.dispose);
        final mode = app.active;
        final ingredient = mode.recipes["Clown's Blood"]!.ingredients
            .firstWhere((i) => i.options.contains('Wolf Blood'));
        mode.selectSubstitute(
          parentName: "Clown's Blood",
          ingredient: ingredient,
          selection: 'Wolf Blood',
        );
        mode.commitInventory('Wolf Blood', '12');
        mode.setIgnoreOwnedIngredients(false);
        final before = app.documentSnapshot.toJson();
        final broker = SharedMarketRepository(
          transport: ChoiceMarketTransport(),
          requestSpacing: Duration.zero,
        );
        addTearDown(broker.dispose);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: AppOverlayCoordinatorHost(
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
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
                        backgroundColor: spec.palette.canvas,
                        body: PlannerView(
                          controller: mode,
                          externalActions: PlannerExternalActions(
                            openRecipeBook: (_) {},
                            copyName: (_) async {},
                            checkPrices: (_) async =>
                                throw StateError('Synthetic market only'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final panel = find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_NeedPanel',
        );
        final button = find.descendant(
          of: panel,
          matching: find.byWidgetPredicate(
            (w) =>
                w is AppSubstituteButton &&
                w.semanticLabel == 'Change ingredient Wolf Blood',
          ),
        );
        expect(button, findsOneWidget);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        tester
            .state<ScrollableState>(
              find
                  .descendant(of: panel, matching: find.byType(Scrollable))
                  .first,
            )
            .position
            .jumpTo(0);
        await tester.pumpAndSettle();
        final name = find
            .descendant(of: panel, matching: find.text('Wolf Blood'))
            .first;
        expect(
          tester.getRect(button).left - tester.getRect(name).right,
          greaterThanOrEqualTo(5.9),
        );
        expect(
          tester.getCenter(button).dy,
          closeTo(tester.getCenter(name).dy, 1),
        );
        expect(tester.takeException(), isNull);
        for (final element in find.byType(Image).evaluate()) {
          await tester.runAsync(
            () => precacheImage((element.widget as Image).image, element),
          );
        }
        await tester.pumpAndSettle();
        final output = Platform.environment['BSL_QUIET_SUBSTITUTE_CAPTURE'];
        if (output != null) {
          final rect = tester.getRect(panel);
          final region = Rect.fromLTWH(
            rect.left,
            rect.top,
            rect.width,
            scale == 1 ? 600 : 1120,
          );
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await tester.runAsync(() async {
            final image = await (boundary.debugLayer! as OffsetLayer).toImage(
              region,
              pixelRatio: 1.5,
            );
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '$output/planner-${spec.id}-$scale.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await tester.tap(button);
        await settle(tester, broker);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('planner-owned-choices-panel')),
          findsOneWidget,
        );
        expect(tester.widget<AppSubstituteButton>(button).selected, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('planner-owned-choices-panel')),
          findsNothing,
        );
        expect(tester.widget<AppSubstituteButton>(button).selected, isFalse);
        expect(app.documentSnapshot.toJson(), before);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
