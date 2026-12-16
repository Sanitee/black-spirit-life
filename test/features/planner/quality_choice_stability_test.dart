import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/features/shared/quality_grade_button.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

const _size = Size(1800, 1200);
const _refresh = PlannerMarketRefresh(
  prices: {},
  stock: {},
  unlistedItemNames: {},
  fetchedAt: 1,
  summary: '',
);

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final spec in RetainedThemeRegistry.themes) {
    for (final scale in [1.0, 2.0]) {
      for (final prices in [false, true]) {
        testWidgets(
          'Onion stays in place through all grades ${spec.id} $scale prices=$prices',
          (tester) async {
            _view(tester);
            final app = fixture.controller(
              catalog,
              CraftMode.cooking,
              'Balenos Meal',
              10000,
            );
            addTearDown(app.dispose);
            final mode = app.active;
            mode.setPricesVisible(prices);
            final inventory = Map.of(mode.state.value.inventory);
            final requests = <PlannerMarketRequest>[];
            await tester.pumpWidget(
              _host(mode, spec, scale, (r) async {
                requests.add(r);
                return _refresh;
              }),
            );
            await tester.pumpAndSettle();
            final scroll = _scroll('planner-need-first');
            var selectedName = 'Onion';
            for (final grade in ['high', 'special', 'normal', 'auto']) {
              final quality = find.byKey(
                ValueKey('need-quality:$selectedName'),
              );
              await tester.scrollUntilVisible(quality, 150, scrollable: scroll);
              await tester.pumpAndSettle();
              final offset = tester
                  .state<ScrollableState>(scroll)
                  .position
                  .pixels;
              final top = tester.getTopLeft(quality).dy;
              if (grade == 'high' && !prices && scale == 1) {
                await _capture(tester, 'onion-before-${spec.id}');
              }
              await tester.tap(
                grade == 'auto'
                    ? find.descendant(of: quality, matching: find.text('Auto'))
                    : _grade(quality, grade),
              );
              await tester.pumpAndSettle();
              if (grade == 'high' && !prices && scale == 1) {
                await _capture(tester, 'onion-after-${spec.id}');
              }
              selectedName = grade == 'high'
                  ? 'High-Quality Onion'
                  : grade == 'special'
                  ? 'Special Onion'
                  : 'Onion';
              final next = find.byKey(ValueKey('need-quality:$selectedName'));
              expect(
                mode.priceRowsVisible.value,
                prices,
                reason: 'A quality refresh must respect Check/Hide Prices.',
              );
              expect(next, findsOneWidget);
              expect(
                tester.state<ScrollableState>(scroll).position.pixels,
                closeTo(offset, 1),
                reason: 'Keep the scroll offset.',
              );
              expect(
                tester.getTopLeft(next).dy,
                closeTo(top, 1),
                reason: 'Keep the edited row at the same visual position.',
              );
              expect(
                find.descendant(
                  of: next,
                  matching: find.byType(QualityGradeButton),
                ),
                findsNWidgets(3),
              );
              if (grade != 'auto') {
                expect(
                  tester
                      .widget<QualityGradeButton>(_grade(next, grade))
                      .selected,
                  isTrue,
                );
              }
              expect(mode.state.value.inventory, inventory);
              expect(tester.takeException(), isNull);
            }
            if (prices) {
              expect(requests.length, 4);
              expect(requests.every((r) => r.forceRefresh), isTrue);
              expect(
                requests[0].namesForRefresh,
                contains('High-Quality Onion'),
              );
            } else {
              expect(requests, isEmpty);
            }
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
      testWidgets(
        'Processing elixir choices remain reachable across craft and buying ${spec.id} $scale',
        (tester) async {
          _view(tester);
          final app = fixture.controller(
            catalog,
            CraftMode.processing,
            'Harmony Draught',
            10000,
          );
          addTearDown(app.dispose);
          final mode = app.active;
          final inventory = Map.of(mode.state.value.inventory);
          await tester.pumpWidget(
            _host(mode, spec, scale, (_) async => _refresh),
          );
          await tester.pumpAndSettle();
          final needScroll = _scroll('planner-need-first');
          final queueScroll = _scroll('planner-craft-queue');
          for (final pair in [
            ('Adaptation Draught', 'Defense Elixir', 'Elixir of Steel Defense'),
            (
              'Berserk Draught',
              'Elixir of Assassination',
              'Elixir of Lethal Assassin',
            ),
            (
              'Berserk Draught',
              'Elixir of Carnage',
              'Elixir of Brutal Carnage',
            ),
          ]) {
            final (parent, green, blue) = pair;
            final needQuality = find.byKey(ValueKey('need-quality:$green'));
            tester.state<ScrollableState>(needScroll).position.jumpTo(0);
            await tester.pumpAndSettle();
            if (_grade(needQuality, 'blue').hitTestable().evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                needQuality,
                180,
                scrollable: needScroll,
              );
            }
            await tester.tap(_grade(needQuality, 'blue'));
            await tester.pumpAndSettle();
            expect(mode.plan.value.steps.any((s) => s.name == blue), isTrue);
            final queueQuality = find.byKey(
              PlannerActionKeys.row('P14', 'queue-title:$parent:$green'),
            );
            tester.state<ScrollableState>(queueScroll).position.jumpTo(0);
            await tester.pumpAndSettle();
            if (_grade(
              queueQuality,
              'normal',
            ).hitTestable().evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                queueQuality,
                150,
                scrollable: queueScroll,
              );
            }
            expect(_grade(queueQuality, 'normal'), findsOneWidget);
            expect(
              tester
                  .widget<QualityGradeButton>(_grade(queueQuality, 'blue'))
                  .selected,
              isTrue,
            );
            if (green == 'Defense Elixir' && scale == 1) {
              await _capture(tester, 'elixir-blue-${spec.id}');
            }
            await tester.tap(_grade(queueQuality, 'normal'));
            await tester.pumpAndSettle();
            expect(
              mode.plan.value.steps.any((s) => s.name == blue),
              isFalse,
              reason: 'Choosing green removes the now-unneeded blue upgrade.',
            );
            tester.state<ScrollableState>(needScroll).position.jumpTo(0);
            await tester.pumpAndSettle();
            if (_grade(needQuality, 'blue').hitTestable().evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                needQuality,
                150,
                scrollable: needScroll,
              );
            }
            expect(
              _grade(needQuality, 'blue'),
              findsOneWidget,
              reason:
                  'The green shopping item must still allow switching back.',
            );
            expect(
              tester
                  .widget<QualityGradeButton>(_grade(needQuality, 'normal'))
                  .selected,
              isTrue,
            );
            expect(mode.state.value.inventory, inventory);
            expect(mode.priceRowsVisible.value, isFalse);
            if (green == 'Defense Elixir' && scale == 1) {
              await _capture(tester, 'elixir-green-${spec.id}');
            }
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }

  testWidgets('late market refresh cannot reopen hidden prices', (
    tester,
  ) async {
    _view(tester);
    final app = fixture.controller(catalog, CraftMode.cooking, 'Beer', 100);
    addTearDown(app.dispose);
    final pending = Completer<PlannerMarketRefresh>();
    await tester.pumpWidget(
      _host(app.active, SakuraNightGardenSpec.theme, 1, (_) => pending.future),
    );
    await tester.pumpAndSettle();
    final mode = app.active;
    mode.setPricesVisible(true);
    final input = mode.plan.value.steps
        .singleWhere((s) => s.name == 'Beer')
        .ingredients
        .first;
    mode.selectNeededIngredientGrade([input], 'high');
    await tester.pump();
    mode.setPricesVisible(false);
    pending.complete(_refresh);
    await tester.pumpAndSettle();
    expect(mode.priceRowsVisible.value, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void _view(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Finder _scroll(String key) => find
    .descendant(
      of: find.byKey(PageStorageKey<String>(key)),
      matching: find.byType(Scrollable),
    )
    .first;
Finder _grade(Finder host, String grade) => find.descendant(
  of: host,
  matching: find.byWidgetPredicate(
    (w) => w is QualityGradeButton && w.grade == grade,
  ),
);
Widget _host(
  ModeFeatureController mode,
  ThemeSpec spec,
  double scale,
  CheckPlannerPrices checkPrices,
) => AppOverlayCoordinatorHost(
  child: MaterialApp(
    theme: spec.materialTheme(),
    home: ThemeSpecScope(
      spec: spec,
      child: MediaQuery(
        data: MediaQueryData(size: _size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('capture'),
            child: PlannerView(
              controller: mode,
              externalActions: PlannerExternalActions(
                openRecipeBook: (_) {},
                copyName: (_) async {},
                checkPrices: checkPrices,
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);
Future<void> _capture(WidgetTester tester, String name) async {
  final directory = Platform.environment['BSL_QUALITY_STABILITY_CAPTURE'];
  if (directory == null) return;
  for (final element in find.byType(Image).evaluate()) {
    await tester.runAsync(
      () => precacheImage((element.widget as Image).image, element),
    );
  }
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File(
      '$directory/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
