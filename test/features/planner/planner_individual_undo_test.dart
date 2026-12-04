import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_quantity_layout.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

const firstName = 'Clear Liquid Reagent';
const secondName = 'Pure Powder Reagent';
const firstButton = ValueKey('planner-undo-recipe:$firstName');

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );

  PlannerApplicationController create() =>
      fixture.controller(catalog, CraftMode.alchemy, 'Harmony Draught', 100);

  void complete(ModeFeatureController mode, String name) {
    final step = mode.plan.value.steps.firstWhere((s) => s.name == name);
    mode.completeStep(step);
    expect(mode.state.value.completedSteps, contains(name));
  }

  test(
    'recipe controller survives reload and keeps global undo valid',
    () async {
      final app = create();
      complete(app.active, firstName);
      complete(app.active, secondName);
      const codec = PlannerStateJsonCodec();
      final saved = codec.decode(codec.encode(app.documentSnapshot));
      await app.dispose();
      final reopened = PlannerApplicationController(
        catalog: catalog,
        initialState: saved,
        saveState: (state) async => state,
      );
      addTearDown(reopened.dispose);
      final mode = reopened.active;
      final otherOwned = mode.state.value.inventory[secondName];
      final review = mode.recipeCompletionReview(firstName)!;
      expect(review.blocked, isFalse);
      reopened.freezeMutationsForRestart();
      expect(
        mode.undoRecipeCompletion(firstName, expectedReceipt: review.token),
        isFalse,
      );
      reopened.resumeMutationsAfterRestartFailure();
      expect(
        mode.undoRecipeCompletion(firstName, expectedReceipt: review.token),
        isTrue,
      );
      expect(mode.state.value.completedSteps, {secondName});
      expect(mode.state.value.inventory[secondName], otherOwned);
      expect(mode.plan.value.steps.map((s) => s.name), contains(firstName));
      expect(mode.undoCompletion(), isTrue);
      expect(mode.state.value.completedSteps, isEmpty);
    },
  );

  test(
    'recipe controller rejects a stale review and edited inventory',
    () async {
      final app = create();
      addTearDown(app.dispose);
      final mode = app.active;
      complete(mode, firstName);
      final review = mode.recipeCompletionReview(firstName)!;
      complete(mode, secondName);
      final current = app.documentSnapshot.toJson();
      expect(
        mode.undoRecipeCompletion(firstName, expectedReceipt: review.token),
        isFalse,
      );
      expect(app.documentSnapshot.toJson(), current);
      final fresh = mode.recipeCompletionReview(firstName)!;
      mode.commitInventory(firstName, '1');
      expect(
        mode.undoRecipeCompletion(firstName, expectedReceipt: fresh.token),
        isFalse,
      );
      expect(mode.state.value.inventory[firstName], 1);
    },
  );

  for (final theme in RetainedThemeRegistry.themes) {
    for (final view in [
      (620.0, 1.0),
      (420.0, 1.0),
      (620.0, 2.0),
      (420.0, 2.0),
    ]) {
      for (final ownedOnly in [false, true]) {
        testWidgets(
          '${ownedOnly ? "covered" : "individual"} undo alignment ${theme.id} $view',
          (tester) async {
            final semantics = tester.ensureSemantics();
            tester.view.physicalSize = const Size(1500, 1400);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final app = create();
            addTearDown(app.dispose);
            final mode = app.active;
            if (ownedOnly) {
              mode.commitInventory(firstName, '100000');
              mode.commitInventory(secondName, '100000');
            } else {
              complete(mode, firstName);
              complete(mode, secondName);
            }
            Widget host(Widget child) => RepaintBoundary(
              key: const ValueKey('screen'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  theme: theme.materialTheme(),
                  home: ThemeSpecScope(
                    spec: theme,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: const Size(1500, 1400),
                        textScaler: TextScaler.linear(view.$2),
                      ),
                      child: Scaffold(
                        backgroundColor: theme.palette.canvas,
                        body: PlannerQuantityLayout(child: child),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpWidget(
              host(
                PlannerPlanColumns(
                  controller: mode,
                  plan: mode.plan.value,
                  externalActions: PlannerExternalActions(
                    openRecipeBook: (_) {},
                    copyName: (_) async {},
                    checkPrices: (_) async =>
                        throw StateError('No live market requests'),
                  ),
                  allowCompletion: true,
                  allowMarketActions: false,
                  queueTitle: 'Craft Queue',
                  needTitle: 'Need First',
                ),
              ),
            );
            await tester.pumpAndSettle();
            final queue = tester.widget(
              find.byWidgetPredicate(
                (w) => w.runtimeType.toString() == '_QueuePanel',
              ),
            );
            await tester.pumpWidget(
              host(
                Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: const ValueKey('capture'),
                    child: ColoredBox(
                      color: theme.palette.canvas,
                      child: SizedBox(
                        width: view.$1,
                        height: view.$2 == 1 ? 480 : 720,
                        child: queue,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(const ValueKey('planner-completed-disclosure')),
            );
            await tester.pumpAndSettle();
            for (final element in find.byType(Image).evaluate()) {
              await tester.runAsync(
                () => precacheImage((element.widget as Image).image, element),
              );
            }
            await tester.pumpAndSettle();
            double? priorRight;
            for (final name in [firstName, secondName]) {
              final row = find.byKey(ValueKey('planner-completed-step:$name'));
              final undo = find.byKey(ValueKey('planner-undo-recipe:$name'));
              final check = find.descendant(
                of: row,
                matching: find.byIcon(Icons.check),
              );
              final r = tester.getRect(row),
                  u = tester.getRect(undo),
                  c = tester.getRect(check);
              expect(u.right, lessThan(c.left));
              expect(c.left - u.right, greaterThanOrEqualTo(7));
              expect(u.center.dy, closeTo(c.center.dy, .5));
              expect(u.width, lessThanOrEqualTo(38));
              expect(u.height, lessThanOrEqualTo(38));
              expect(c.right, lessThanOrEqualTo(r.right));
              if (priorRight != null) expect(u.right, closeTo(priorRight, .5));
              priorRight = u.right;
              final button = tester.widget<IconButton>(undo);
              expect(button.tooltip, isNull);
              expect(button.iconSize, 16);
              expect(
                find.bySemanticsLabel(
                  ownedOnly ? 'Craft $name again for this plan' : 'Undo $name',
                ),
                findsOneWidget,
              );
            }
            expect(tester.takeException(), isNull);
            semantics.dispose();
            await capture(
              tester,
              '${ownedOnly ? "owned-" : ""}rows-${theme.id}-${view.$1.toInt()}-${view.$2}',
            );
            final before = app.documentSnapshot.toJson();
            await tester.tap(find.byKey(firstButton));
            await tester.pumpAndSettle();
            if (ownedOnly) {
              expect(find.text('Undo craft'), findsNothing);
              expect(
                mode.plan.value.steps.map((s) => s.name),
                contains(firstName),
              );
              expect(
                mode.plan.value.steps.map((s) => s.name),
                isNot(contains(secondName)),
              );
              expect(mode.state.value.inventory[firstName], 100000);
              expect(mode.state.value.inventory[secondName], 100000);
              expect(mode.state.value.completedSteps, isEmpty);
              expect(mode.recipeCompletionReview(firstName), isNull);
              expect(tester.takeException(), isNull);
              await tester.pumpWidget(const SizedBox.shrink());
              return;
            }
            expect(find.text('Undo craft'), findsOneWidget);
            expect(app.documentSnapshot.toJson(), before);
            expect(
              find.byKey(ValueKey('planner-review-item:$firstName')),
              findsOneWidget,
            );
            expect(
              find.byKey(ValueKey('planner-review-item:$secondName')),
              findsNothing,
            );
            expect(tester.takeException(), isNull);
            await capture(
              tester,
              'review-${theme.id}-${view.$1.toInt()}-${view.$2}',
              review: true,
            );
            await tester.tap(
              find.byKey(const ValueKey('planner-undo-confirm')),
            );
            await tester.pumpAndSettle();
            expect(mode.state.value.completedSteps, {secondName});
            expect(mode.state.value.inventory[firstName] ?? 0, 0);
            expect(mode.state.value.inventory[secondName], greaterThan(0));
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }

  testWidgets('reopened owned row moves into the live queue immediately', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    mode.commitInventory(firstName, '100000');
    mode.commitInventory(secondName, '100000');
    final stock = Map.of(mode.state.value.inventory);
    await tester.pumpWidget(
      AppOverlayCoordinatorHost(
        child: MaterialApp(
          theme: SakuraNightGardenSpec.theme.materialTheme(),
          home: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: Scaffold(
              body: PlannerQuantityLayout(
                child: AnimatedBuilder(
                  animation: mode.plan,
                  builder: (context, _) => PlannerPlanColumns(
                    controller: mode,
                    plan: mode.plan.value,
                    externalActions: PlannerExternalActions(
                      openRecipeBook: (_) {},
                      copyName: (_) async {},
                      checkPrices: (_) async =>
                          throw StateError('No live market'),
                    ),
                    allowCompletion: true,
                    allowMarketActions: false,
                    queueTitle: 'Craft Queue',
                    needTitle: 'Need First',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('planner-completed-disclosure')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(firstButton), findsOneWidget);
    await tester.tap(find.byKey(firstButton));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('planner-completed-step:$firstName')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('planner-completed-step:$secondName')),
      findsOneWidget,
    );
    expect(find.byKey(firstButton), findsNothing);
    expect(mode.plan.value.steps.map((s) => s.name), contains(firstName));
    expect(mode.state.value.inventory, stock);
    expect(find.text('Undo craft'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dependent craft explains block without changing inventory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = create();
    addTearDown(app.dispose);
    final mode = app.active;
    complete(mode, firstName);
    complete(mode, "Clown's Blood");
    final review = mode.recipeCompletionReview(firstName)!;
    expect(review.blocked, isTrue);
    expect(review.blockingRecipe, "Clown's Blood");
    final before = app.documentSnapshot.toJson();
    await tester.pumpWidget(
      MaterialApp(
        home: ThemeSpecScope(
          spec: StandardSpec.theme,
          child: Scaffold(
            body: PlannerQuantityLayout(
              child: PlannerPlanColumns(
                controller: mode,
                plan: mode.plan.value,
                externalActions: PlannerExternalActions(
                  openRecipeBook: (_) {},
                  copyName: (_) async {},
                  checkPrices: (_) async => throw StateError('No live market'),
                ),
                allowCompletion: true,
                allowMarketActions: false,
                queueTitle: 'Craft Queue',
                needTitle: 'Need First',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('planner-completed-disclosure')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(firstButton));
    await tester.pumpAndSettle();
    expect(find.text("Undo Clown's Blood first."), findsOneWidget);
    final confirm = tester.widget<AppButton>(
      find.byKey(const ValueKey('planner-undo-confirm')),
    );
    expect(confirm.onPressed, isNull);
    expect(app.documentSnapshot.toJson(), before);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Future<void> capture(
  WidgetTester tester,
  String name, {
  bool review = false,
}) async {
  final directory = Platform.environment['BSL_UNDO_CAPTURE'];
  if (directory == null) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(ValueKey(review ? 'screen' : 'capture')),
    );
    final picture = review
        ? await (boundary.debugLayer! as OffsetLayer).toImage(
            tester.getRect(
              find.byKey(const ValueKey('planner-undo-review-panel')),
            ),
            pixelRatio: 1.5,
          )
        : await boundary.toImage(pixelRatio: 1.5);
    final data = await picture.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$directory/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    picture.dispose();
  });
}
