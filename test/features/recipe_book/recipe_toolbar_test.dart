import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/choice_market_transport.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_BOOK_REVIEW'];
  if (Platform.isWindows) {
    setUpAll(() async {
      await loadNativePreviewFonts();
      final icons = FontLoader('BSLProcessing')
        ..addFont(
          File(
            'assets/fonts/processing.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      await icons.load();
    });
  }
  for (final mode in CraftMode.values) {
    testWidgets(
      'Recipe Book toolbar in ${mode.name}',
      (t) async {
        configureApplicationTestSurface(t, const Size(1582, 982));
        final theme = WaterThemes.koiRain;
        final h = (await t.runAsync(
          () => ApplicationTestHarness.create(
            backgroundId: theme.id,
            activeMode: mode,
          ),
        ))!;
        final market = SharedMarketRepository(
          transport: ChoiceMarketTransport(),
          requestSpacing: Duration.zero,
        );
        final boundary = GlobalKey();
        await t.pumpWidget(
          AppOverlayCoordinatorHost(
            child: ThemeSpecScope(
              spec: theme,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: theme.materialTheme(),
                builder: (_, child) =>
                    RepaintBoundary(key: boundary, child: child!),
                home: Scaffold(
                  body: ApplicationWorkspace(
                    bundle: h.bundle,
                    sharedMarket: market,
                    enableOpportunityAutoCheck: false,
                    enableBetaUpdates: false,
                    diagnosticDeferFishPrewarm: true,
                    fishMapWorkspace: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> settle() async {
          for (var i = 0; i < 9; i++) {
            await t.pump(const Duration(milliseconds: 100));
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
          }
          expect(t.takeException(), isNull);
        }

        Future<void> snap(String name) async {
          if (capture == null) return;
          final layer =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          await t.runAsync(() async {
            final image = await layer.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '$capture/$name-after.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        Future<void> tap(Finder f) async {
          await t.tap(f);
          await settle();
        }

        Finder keyed(String key) => find.byKey(ValueKey(key));

        try {
          await settle();
          await tap(keyed('top-workspace-tab-planner'));
          Future<void> pair(String name) async {
            for (final (suffix, w, h, s) in [
              ('', 1582.0, 982.0, 1.0),
              (
                '-medium',
                mode == CraftMode.processing ? 1366.0 : 1200.0,
                768.0,
                1.0,
              ),
              ('-small', 1140.0, 760.0, 1.3),
            ]) {
              t.view.physicalSize = Size(w, h);
              t.platformDispatcher.textScaleFactorTestValue = s;
              await settle();
              for (final element in find.byType(Image).evaluate()) {
                await t.runAsync(
                  () => precacheImage((element.widget as Image).image, element),
                );
              }
              await settle();
              await snap('$name$suffix');
              if (s == 1) {
                expect(
                  t.getCenter(keyed('R21')).dy,
                  closeTo(t.getCenter(keyed('R03')).dy, 1),
                  reason: 'Prices should follow search on the same row at $w',
                );
              }
            }
            t.view.physicalSize = const Size(1582, 982);
            t.platformDispatcher.textScaleFactorTestValue = 1;
            await settle();
          }

          await tap(keyed('P03'));
          await pair(mode.name);
          final row = [
            'R03',
            'R05:recipe-name',
            'R05',
            if (mode == CraftMode.processing) 'R07',
            'R04',
            'R23',
            'R21',
          ];
          final first = t.getCenter(keyed('R03')).dy;
          for (final key in row) {
            expect(
              t.getCenter(keyed(key)).dy,
              closeTo(first, 1),
              reason: '$mode: $key wraps',
            );
          }
          expect(find.text('SEARCH RECIPES'), findsNothing);
          expect(
            find.descendant(
              of: keyed('R21'),
              matching: find.text('Check Prices'),
            ),
            findsOneWidget,
          );
          if (mode == CraftMode.cooking) {
            expect(find.text('Residence Cooking'), findsWidgets);
            await tap(keyed('R05'));
            final search = find.descendant(
              of: keyed('R03'),
              matching: find.byType(TextField),
            );
            await t.enterText(search, 'Potato');
            await settle();
            expect(keyed('R11:Beer'), findsOneWidget);
            expect(find.text('Residence Cooking'), findsWidgets);
            await snap('potato');
            await tap(keyed('R03:clear'));
            await tap(keyed('R05:recipe-name'));
            await t.enterText(search, 'Leavening Agent');
            await settle();
            expect(find.text('Search by ingredient'), findsOneWidget);
            await tap(keyed('book-recover'));
            expect(
              t.widget<TextField>(search).controller!.text,
              'Leavening Agent',
            );
            expect(keyed('book-recover'), findsNothing);
            expect(
              t
                  .widget<RecipeBookModal>(find.byType(RecipeBookModal))
                  .controller
                  .snapshot
                  .entries,
              isNotEmpty,
            );
            await tap(keyed('R03:clear'));
            await tap(keyed('R05:recipe-name'));
            await tap(keyed('R04'));
            expect(find.text('No favorites yet'), findsOneWidget);
            await tap(keyed('book-recover'));
            expect(find.text('Residence Cooking'), findsWidgets);
            final origin = t.getTopLeft(keyed('R21'));
            await tap(keyed('R21'));
            expect(keyed('R22'), findsOneWidget);
            expect(keyed('R29'), findsOneWidget);
            expect(find.text('Ingredients available'), findsOneWidget);
            expect(keyed('R28'), findsOneWidget);
            expect(
              t.getCenter(keyed('R29')).dy,
              closeTo(t.getCenter(keyed('R28')).dy, 1),
            );
            expect(t.getTopLeft(keyed('R21')), origin);
            await tap(keyed('R29'));
            final book = t
                .widget<RecipeBookModal>(find.byType(RecipeBookModal))
                .controller;
            expect(
              book.snapshot.entries.map((entry) => entry.name),
              contains('Beer'),
            );
            expect(book.ingredientsAvailableOnly, isTrue);
            await snap('prices');
            t.view.physicalSize = const Size(1140, 760);
            t.platformDispatcher.textScaleFactorTestValue = 1.3;
            await settle();
            await snap('prices-small');
            t.view.physicalSize = const Size(1582, 982);
            t.platformDispatcher.textScaleFactorTestValue = 1;
            await settle();
            await tap(keyed('R21'));
            expect(keyed('R22'), findsNothing);
            expect(keyed('R29'), findsNothing);

            // Both Cooking and Processing should be reachable from one table.
            final app = h.bundle.controller;
            const source = 'Bukpo Gukbap';
            const output = 'Special: Bukpo Gukbap';
            final used = find.byKey(RecipeBookKeys.usedIn(source));
            final panel = find.byKey(RecipeBookKeys.usedInPanel(source));
            final previousProcessing =
                app.modes[CraftMode.processing]!.state.value.target;
            for (final destination in [
              CraftMode.cooking,
              CraftMode.processing,
            ]) {
              if (destination == CraftMode.processing) {
                await tap(keyed('P03'));
              }
              await t.enterText(search, 'Bukpo');
              await settle();
              expect(
                find.descendant(of: used, matching: find.text('Used in 1')),
                findsOneWidget,
              );
              await tap(used);
              expect(
                find.descendant(
                  of: panel,
                  matching: find.byType(RecipeIngredientTable),
                ),
                findsOneWidget,
              );
              Finder modeButton(CraftMode mode) => find
                  .descendant(of: panel, matching: find.text(mode.label))
                  .hitTestable();
              expect(
                find.descendant(
                  of: panel,
                  matching: find.text('Set planner target'),
                ),
                findsOneWidget,
              );
              expect(modeButton(CraftMode.cooking), findsOneWidget);
              expect(modeButton(CraftMode.processing), findsOneWidget);
              if (destination == CraftMode.cooking) {
                await snap('uses');
              } else {
                t.view.physicalSize = const Size(1140, 760);
                t.platformDispatcher.textScaleFactorTestValue = 1.3;
                await settle();
                await snap('uses-small');
              }
              await tap(modeButton(destination));
              expect(app.active.mode, destination);
              expect(app.active.state.value.target, output);
              expect(app.modes[CraftMode.cooking]!.state.value.target, output);
              if (destination == CraftMode.cooking) {
                expect(
                  app.modes[CraftMode.processing]!.state.value.target,
                  previousProcessing,
                );
              }
            }
          }
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await settle();
          await market.close();
          await t.runAsync(h.dispose);
        }
      },
      skip:
          !Platform.isWindows ||
          !const bool.fromEnvironment('BSL_LOCAL_BETA') ||
          !const bool.fromEnvironment('BSL_GUKBAP_LAB') ||
          !const bool.fromEnvironment('BSL_ATELIER_TRIAL') ||
          !const bool.fromEnvironment('BSL_IMPERIAL_PREVIEW') ||
          !const bool.fromEnvironment('BSL_MARKET_EXCHANGE_TRIAL'),
    );
  }
}
