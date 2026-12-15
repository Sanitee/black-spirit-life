import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/planner/planner_models.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_contracts.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_keys.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_quantity_layout.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner_shared.dart';
import 'package:bdo_craft_planner_flutter/features/shared/processing_method_label.dart';
import 'package:bdo_craft_planner_flutter/features/shared/recipe_switch_controls.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(() async {
    await loadNativePreviewFonts();
    await (FontLoader(
      'BSLProcessing',
    )..addFont(rootBundle.load('assets/fonts/processing.otf'))).load();
  });
  test('processing menu glyphs are distinct and scoped to menu methods', () {
    const menu = [
      'Shaking',
      'Grinding',
      'Chopping',
      'Drying',
      'Filtering',
      'Heating',
      'Repair',
      'Simple Alchemy',
      'Simple Cooking',
      'Imperial Cooking',
      'Imperial Alchemy',
      'Guild Processing',
      'Manufacture',
    ];
    expect(
      menu.map((method) => ProcessingMethodLabel.iconFor(method)?.codePoint),
      List.generate(menu.length, (index) => 0xe001 + index),
    );
    expect(
      ProcessingMethodLabel.iconFor('Thinning'),
      ProcessingMethodLabel.iconFor('Filtering'),
    );
    expect(
      ProcessingMethodLabel.iconFor('simple_alchemy'),
      ProcessingMethodLabel.iconFor('Simple Alchemy'),
    );
    for (final other in [
      'Cooking',
      'Residence Alchemy',
      'NPC Exchange',
      'Other',
    ]) {
      expect(ProcessingMethodLabel.iconFor(other), isNull);
    }
  });
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final theme in RetainedThemeRegistry.themes) {
    for (final view in [
      (600.0, 1.0),
      (460.0, 1.0),
      (600.0, 2.0),
      (460.0, 2.0),
    ]) {
      for (final target in [
        'Berserk Draught',
        'Seafood Cron Meal',
        'Crystal Extraction Tool',
      ]) {
        testWidgets('compact queue $target ${theme.id} $view', (tester) async {
          tester.view.physicalSize = const Size(1200, 1600);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final app = fixture.controller(
            catalog,
            target == 'Berserk Draught'
                ? CraftMode.alchemy
                : CraftMode.processing,
            target,
            10000,
          );
          final mode = app.active;
          final full = mode.plan.value;
          final step = full.steps.firstWhere((s) => s.name == target);
          Widget host(Widget child) => MaterialApp(
            theme: theme.materialTheme(),
            home: ThemeSpecScope(
              spec: theme,
              child: MediaQuery(
                data: MediaQueryData(
                  size: const Size(1200, 1600),
                  textScaler: TextScaler.linear(view.$2),
                ),
                child: Scaffold(
                  backgroundColor: theme.palette.surfaceInset,
                  body: PlannerQuantityLayout(child: child),
                ),
              ),
            ),
          );
          // Obtain the real card through the public planner, without a product
          // preview adapter or accessing any user's profile.
          await tester.pumpWidget(
            host(
              PlannerPlanColumns(
                controller: mode,
                plan: PlanResult(
                  target: target,
                  want: full.want,
                  steps: [step],
                  missing: const [],
                  empty: false,
                ),
                externalActions: PlannerExternalActions(
                  openRecipeBook: (_) {},
                  copyName: (_) async {},
                  checkPrices: (_) async =>
                      throw StateError('No market requests'),
                ),
                allowCompletion: true,
                allowMarketActions: false,
                queueTitle: 'Craft Queue',
                needTitle: 'Need First',
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(PlannerActionKeys.row('P09', target)));
          await tester.pumpAndSettle();
          final card = tester.widget(
            find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_QueueStepCard',
            ),
          );
          await tester.pumpWidget(
            host(
              SingleChildScrollView(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: const ValueKey('capture'),
                    child: ColoredBox(
                      color: theme.palette.surfaceInset,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: SizedBox(width: view.$1, child: card),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final element in find.byType(Image).evaluate()) {
            await tester.runAsync(
              () => precacheImage((element.widget as Image).image, element),
            );
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final title = find.text(target).first;
          final label = target == 'Seafood Cron Meal'
              ? 'Simple Cooking'
              : 'Simple Alchemy';
          final method = find.text(label);
          final glyph = find.byIcon(ProcessingMethodLabel.iconFor(label)!);
          expect(glyph, findsOneWidget);
          expect(
            tester.getRect(glyph).right,
            lessThan(tester.getRect(method).left),
          );
          expect(
            tester.getRect(glyph).center.dy,
            closeTo(tester.getRect(method).center.dy, 1),
          );
          final batch = find.text('Batch');
          expect(batch, findsOneWidget);
          expect(
            tester.getRect(batch).top,
            greaterThan(tester.getRect(title).bottom),
          );
          final capture = tester.getRect(find.byKey(const ValueKey('capture')));
          for (final element in find.byType(RecipeSwitchChoice).evaluate()) {
            final choice = find.byElementPredicate(
              (e) => identical(e, element),
            );
            final r = tester.getRect(choice);
            expect(r.left, greaterThanOrEqualTo(capture.left));
            expect(r.right, lessThanOrEqualTo(capture.right));
            expect(r.height, greaterThanOrEqualTo(30));
            if (view.$2 == 1) expect(r.height, lessThan(37));
          }
          for (final element in find.byType(RecipeSwitchAxis).evaluate()) {
            final axis = find.byElementPredicate((e) => identical(e, element));
            final label = find
                .descendant(of: axis, matching: find.byType(Text))
                .first;
            final group = find.descendant(
              of: axis,
              matching: find.byType(RecipeSwitchGroup),
            );
            expect(
              tester.getRect(label).center.dy,
              closeTo(tester.getRect(group).center.dy, 1),
            );
          }
          if (target == 'Berserk Draught' && view.$2 == 1) {
            expect(
              tester.getRect(method).center.dy,
              closeTo(tester.getRect(batch).center.dy, 1),
            );
            expect(
              tester.getRect(batch).left - tester.getRect(method).right,
              greaterThan(18),
            );
            expect(
              tester.getRect(find.text('10×')).center.dy,
              closeTo(tester.getRect(find.text('100×')).center.dy, 1),
            );
          }
          final directory = Platform.environment['BSL_SWITCH_CAPTURE'];
          if (directory != null) {
            await tester.runAsync(() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('capture')),
              );
              final image = await boundary.toImage(pixelRatio: 1.5);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final file = File(
                '$directory/${target.replaceAll(' ', '-')}-${theme.id}-${view.$1.toInt()}-${view.$2}.png',
              );
              await file.parent.create(recursive: true);
              await file.writeAsBytes(data!.buffer.asUint8List());
              image.dispose();
            });
          }
          await tester.pumpWidget(const SizedBox());
          await app.dispose();
        });
      }
    }
  }
}
