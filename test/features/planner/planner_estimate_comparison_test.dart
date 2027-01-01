import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/appearance/appearance_view.dart';
import 'package:bdo_craft_planner_flutter/features/data/data_view.dart';
import 'package:bdo_craft_planner_flutter/features/inventory/inventory.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';
import 'planner_test_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_COMPARE_CAPTURE'];
  if (capture != null) setUpAll(loadNativePreviewFonts);
  final compare = find.byKey(const ValueKey('compare-planner-estimate'));
  final details = find.byKey(const ValueKey('planner-estimate-detail'));

  testWidgets(
    'a quest recipe can be selected in one tap or by words in any order',
    (tester) async {
      await setPlannerTestSize(tester, const Size(1560, 900));
      final h = PlannerTestHarness(activeMode: CraftMode.cooking);
      addTearDown(h.controller.dispose);
      final mode = h.controller.active;
      await tester.pumpWidget(h.bonusHost());
      await tester.pumpAndSettle();
      if (const bool.fromEnvironment('BSL_ATELIER_TRIAL')) {
        await tester.tap(
          find.byKey(const ValueKey('bonus-quick:Pickled Vegetables')),
        );
        await tester.pumpAndSettle();
        expect(mode.state.value.bonusTarget, 'Pickled Vegetables');
      }
      tester.view.physicalSize = const Size(960, 820);
      await tester.pumpWidget(h.bonusHost(textScaler: TextScaler.linear(1.4)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(BonusActionKeys.b01), 'meat grilled');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(mode.state.value.bonusTarget, 'Grilled Bird Meat');
      expect(mode.state.value.target, 'Beer');
    },
  );

  testWidgets('a quote follows the batch and leaves saved preferences alone', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1200, 800));
    final h = PlannerTestHarness(activeMode: CraftMode.cooking);
    addTearDown(h.controller.dispose);
    final mode = h.controller.active;
    await tester.pumpWidget(h.plannerHost());
    await tester.pumpAndSettle();
    final current = mode.plan.value.steps.single.ingredients.single;
    final names = {'Wheat': 'Wheat'};
    final quantities = {'Wheat': current.need.toInt()};
    final before = h.controller.documentSnapshot;
    mode.showEstimatedInputs(names, quantities: quantities);
    await tester.pumpAndSettle();
    expect(compare, findsNothing);
    mode.showEstimatedInputs(
      names,
      quantities: quantities,
      owned: {'Wheat': 3},
      source: 'Market Picks',
    );
    names['Wheat'] = 'Potato';
    await tester.pumpAndSettle();
    expect(compare, findsOneWidget);
    expect(mode.inputEstimate.value!.inputs['Wheat']!.name, 'Wheat');
    await tester.tap(compare);
    await tester.pumpAndSettle();
    expect(find.text('Market Picks estimate'), findsOneWidget);
    expect(find.textContaining('Use 3 · Buy'), findsOneWidget);
    expect(h.controller.documentSnapshot, same(before));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(details, findsNothing);
    mode.navigate('inventory');
    mode.navigate('plan');
    await tester.pumpAndSettle();
    expect(compare, findsOneWidget);
    mode.commitAmount('20');
    await tester.pumpAndSettle();
    expect(compare, findsNothing);
    mode.showEstimatedInputs(names);
    mode.selectTarget('Pickled Vegetables');
    expect(mode.inputEstimate.value, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Coconut Cocktail compares the real quoted and saved grades', (
    tester,
  ) async {
    await setPlannerTestSize(tester, const Size(1190, 816));
    final h = (await tester.runAsync(
      () => ApplicationTestHarness.create(activeMode: CraftMode.cooking),
    ))!;
    final controller = h.bundle.controller.active;
    controller.updateState((s) => s.copyWith(cookingMastery: 1894));
    expect(controller.selectTarget('Coconut Cocktail'), isTrue);
    controller.commitAmount('16200');
    controller.selectIngredientGrade(
      parentName: 'Coconut Cocktail',
      ingredientName: 'Makgeolli',
      grade: 'blue',
    );
    final before = controller.state.value;
    final quote = {
      for (final item
          in controller.plan.value.steps
              .singleWhere((s) => s.name == 'Coconut Cocktail')
              .ingredients)
        item.original: item.name,
      'Makgeolli': 'Makgeolli',
    };
    controller.showEstimatedInputs(
      quote,
      quantities: {
        'Makgeolli': 4865,
        'Essence of Liquor': 9730,
        'Mineral Water': 24325,
      },
      owned: {
        'Makgeolli': 0,
        'Essence of Liquor': 9730,
        'Mineral Water': 24325,
      },
    );
    final boundary = GlobalKey();
    final spec = WaterThemes.koiRain;
    final actions = PlannerExternalActions(
      openRecipeBook: (_) {},
      copyName: (_) async {},
      checkPrices: (_) async => throw UnsupportedError('Offline'),
    );
    Widget host(Widget body) => RepaintBoundary(
      key: boundary,
      child: AppOverlayCoordinatorHost(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: spec.materialTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(1.25),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: ThemeSpecScope(
            spec: spec,
            child: Scaffold(backgroundColor: spec.palette.canvas, body: body),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      host(PlannerView(controller: controller, externalActions: actions)),
    );
    await tester.pumpAndSettle();
    expect(compare, findsOneWidget);
    final order = tester.state<EditableTextState>(
      find.descendant(
        of: find.byKey(PlannerActionKeys.p02),
        matching: find.byType(EditableText),
      ),
    );
    expect(order.widget.controller.text, '16.200');
    expect(order.widget.scrollController!.position.maxScrollExtent, 0);
    await tester.tap(compare);
    await tester.pumpAndSettle();
    for (final label in [
      'Makgeolli',
      'Full-bodied Makgeolli',
      'Buy 4.865',
      'Use 9.730',
    ]) {
      expect(
        find.descendant(of: details, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(controller.state.value, same(before));
    expect(controller.plan.value.want, 16200);
    Future<void> snap(String name) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
      final layer =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await layer.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '$capture/$name.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    if (capture != null) {
      await snap('planner-quote');
      await tester.pumpWidget(
        host(BonusView(controller: controller, externalActions: actions)),
      );
      await snap('planner-bonus');
      await tester.pumpWidget(
        host(
          InventoryView(
            controller: controller,
            externalActions: InventoryExternalActions(
              confirmClear: (_) async => false,
              confirmDelete: (_) async => false,
              copyName: (_) async {},
              reportTransaction: (_) {},
              offerUndo: (_) {},
              reportUndo: (_) {},
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(InventoryActionKeys.filter('cookingPlan')));
      await snap('planner-stock');
      final pass = Platform.environment['BSL_COMPARE_PASS'];
      if (pass != null) {
        await tester.pumpWidget(
          host(DataView(controller: h.bundle.controller)),
        );
        await snap('profile-$pass');
        await tester.pumpWidget(
          host(AppearanceView(controller: h.bundle.controller)),
        );
        await snap('themes-$pass');
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(h.dispose);
    expect(tester.takeException(), isNull);
  });
}
