import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/formatting/planner_formatters.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/gukbap_usage.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

final class _Offline implements OpportunityMarketTransport {
  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async => OpportunityHttpResponse(
    statusCode: 200,
    bytes: Uint8List.fromList('{"resultCode":0,"resultMsg":""}'.codeUnits),
  );
  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_CAPTURE'];
  if (Platform.isWindows) {
    setUpAll(() async {
      await loadNativePreviewFonts();
      await (FontLoader('BSLProcessing')..addFont(
            File(
              'assets/fonts/processing.otf',
            ).readAsBytes().then(ByteData.sublistView),
          ))
          .load();
    });
  }
  testWidgets(
    'Fitness labels follow the two Yukjo Gukbap steps at desktop and enlarged text sizes',
    (t) async {
      configureApplicationTestSurface(t, const Size(1570, 980));
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: theme.id,
          activeMode: CraftMode.cooking,
          view: 'plan',
        ),
      ))!;
      final app = h.bundle.controller;
      app.setResourceMapNodeNetworkPreferences(
        app.resourceMapNodeNetworkPreferences.value.copyWith(
          contributionPointBudget: 600,
        ),
      );
      final cook = app.active;
      cook.updateState(
        (s) => s.copyWith(
          cookingMastery: 1894,
          ignoreIngredientInventory: false,
          target: 'Special: Yukjo Gukbap',
          want: 20,
        ),
      );
      for (final entry in const {
        'Soybean Paste': 40,
        'Cooked Rice': 20,
        'Napa Cabbage': 18,
        'Pork': 11,
      }.entries) {
        expect(cook.commitInventory(entry.key, entry.value.toString()), isTrue);
      }
      final market = SharedMarketRepository(
        transport: _Offline(),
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
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$capture/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      void verifySteps() {
        for (final name in const ['Yukjo Gukbap', 'Special: Yukjo Gukbap']) {
          final details = find.byKey(ValueKey('planner-queue-details:$name'));
          final status = find.descendant(
            of: details,
            matching: find.byType(GukbapUsage),
          );
          expect(status, findsOneWidget);
          final special = name.startsWith('Special');
          final exp = formatQuantity(special ? 110000 : 90000);
          for (final label in [
            special ? 'Simple Cooking' : 'Cooking',
            special ? 'Strength Lv. 51+' : 'Strength Lv. 41+',
            '+$exp EXP',
          ]) {
            expect(
              find.descendant(of: details, matching: find.text(label)),
              findsOneWidget,
            );
          }
        }
      }

      try {
        await settle();
        for (final e in find.byType(Image).evaluate()) {
          await t.runAsync(() => precacheImage((e.widget as Image).image, e));
        }
        await settle();
        await t.tap(find.text('Ingredients').last);
        await settle();
        await snap('queue');
        verifySteps();
        await t.tap(find.text('Ingredients').first);
        await settle();
        await t.tap(find.text('Ingredients').last);
        await settle();
        t.view.physicalSize = const Size(1200, 752);
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await settle();
        await snap('queue-small');
        verifySteps();
        cook.updateState((s) => s.copyWith(target: 'Beer'));
        await settle();
        expect(find.byType(GukbapUsage), findsNothing);
        expect(
          find.byKey(const ValueKey('planner-queue-details:Beer')),
          findsOneWidget,
        );
        app.switchMode(CraftMode.processing);
        app.active.updateState(
          (s) => s.copyWith(
            view: 'plan',
            target: 'Special: Yukjo Gukbap',
            want: 20,
          ),
        );
        await settle();
        expect(find.byType(GukbapUsage), findsOneWidget);
        expect(find.text('Strength Lv. 51+'), findsOneWidget);
        expect(find.text('Simple Cooking'), findsOneWidget);
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_LOCAL_BETA') ||
        !const bool.fromEnvironment('BSL_GUKBAP_LAB'),
  );
}
