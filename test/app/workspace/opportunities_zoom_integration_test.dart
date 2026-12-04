import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/window/window_host_service.dart';
import 'package:bdo_craft_planner_flutter/features/appearance/planner_size_title_action.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_controller.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

const _captureKey = ValueKey('opportunities-zoom-shell-capture');
const _trigger = ValueKey('opportunities-size-title-action');
const _popup = ValueKey('opportunities-appearance-popover');
const _slider = ValueKey('opportunities-appearance-zoom-slider');

void main() {
  setUpAll(_loadFonts);
  for (final background in [
    'sakura-night-garden',
    'illuminated-ledger',
    'greenhouse',
  ]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        '$background Exchanges title zoom retains shell at ${textScale * 100}% text',
        (tester) async {
          configureApplicationTestSurface(
            tester,
            const Size(1566, 991),
            textScaleFactor: textScale,
          );
          final original = (await tester.runAsync(
            () => ApplicationTestHarness.create(backgroundId: background),
          ))!;
          final harness = original.rebindControllerInCurrentZone();
          await tester.runAsync(original.disposeControllerOnly);
          await tester.runAsync(BdoResourceMapLoader.loadBundled);
          await tester.runAsync(BdoWorkerEconomicsLoader.loadBundled);
          final window = _Window();
          final previousShadows = debugDisableShadows;
          debugDisableShadows = false;
          try {
            final planner = harness.bundle.controller;
            await tester.pumpWidget(
              RepaintBoundary(
                key: _captureKey,
                child: BdoCraftPlannerApp(
                  applicationFuture: Future.value(harness.bundle),
                  marketGateway: const EmptyMarketGateway(),
                  windowHost: window,
                  enableOpportunityAutoCheck: false,
                  enableBetaUpdates: false,
                ),
              ),
            );
            await _settle(tester);
            final plannerTrigger = tester.getRect(
              find.byKey(PlannerSizeTitleAction.triggerKey),
            );
            final plannerDocument = planner.documentSnapshot;
            final plannerScale = planner.plannerContentScale.value;
            final plan = planner.active.plan.value;
            await tester.tap(_tab('opportunities'));
            await tester.pump();
            final workspace = find.byType(OpportunitiesWorkspace);
            final OpportunitiesController controller = tester
                .widget<OpportunitiesWorkspace>(workspace)
                .controller;
            await _completeIo(tester, controller.ready);
            controller.cancel();
            await _settle(tester);
            final element = tester.element(workspace);
            await tester.tap(find.byKey(_trigger));
            await _settle(tester);
            expect(find.byKey(_slider), findsOneWidget);
            final slider = tester.widget<AppSlider>(find.byKey(_slider));
            if (slider.onChanged != null) {
              await tester.tapAt(
                tester.getRect(find.byKey(_slider)).centerRight -
                    const Offset(12, 0),
              );
            }
            await _settle(tester);
            expect(tester.getRect(find.byKey(_trigger)), plannerTrigger);
            expect(planner.documentSnapshot, same(plannerDocument));
            expect(planner.active.plan.value, same(plan));
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await _settle(tester);
            expect(find.byKey(_popup), findsNothing);
            await _settle(tester);
            final search = find.descendant(
              of: find.byKey(const ValueKey('exchange-search')),
              matching: find.byType(EditableText),
            );
            if (background == 'sakura-night-garden' && textScale == 1) {
              await _capture(tester, 'browse-all');
              await tester.enterText(search, 'Milk');
              await _settle(tester);
              expect(find.text('120 Milk for 10'), findsOneWidget);
              expect(find.text('50 Milk for 25'), findsOneWidget);
              await tester.tap(
                find.byKey(const ValueKey('exchange-currency-witchs-delicacy')),
              );
              await _settle(tester);
              final rewards = find.byKey(
                const PageStorageKey('exchange-witchs-delicacy'),
              );
              expect(
                find.descendant(of: rewards, matching: find.text('120× Milk')),
                findsOneWidget,
              );
              expect(
                find.descendant(of: rewards, matching: find.text('Beer')),
                findsNothing,
              );
              await _capture(tester, 'find-milk');
              await tester.tap(find.byTooltip('Clear search'));
              await _settle(tester);
              expect(
                find.descendant(
                  of: rewards,
                  matching: find.textContaining('Beer'),
                ),
                findsWidgets,
              );
            }
            await tester.enterText(search, 'Coelacanth');
            await _settle(tester);
            final option = find.byKey(
              const ValueKey('exchange-currency-wallet-768923'),
            );
            await tester.ensureVisible(option);
            await tester.tap(option);
            await _settle(tester);
            expect(controller.currency.item.id, 768923);
            if (textScale == 1) await _capture(tester, background);
            await tester.tap(_tab('planner'));
            await _settle(tester);
            expect(planner.plannerContentScale.value, plannerScale);
            await tester.tap(_tab('opportunities'));
            await _settle(tester);
            expect(tester.element(workspace), same(element));
            expect(controller.currency.item.id, 768923);
            expect(tester.takeException(), isNull);
          } finally {
            if (window.beforeClose != null) {
              await _completeIo(tester, window.beforeClose!());
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await _completeIo(tester, harness.dispose());
            debugDisableShadows = previousShadows;
          }
        },
      );
    }
  }
}

Finder _tab(String name) => find.byKey(ValueKey('top-workspace-tab-$name'));

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await Future.wait([
      for (final element in find.byType(Image).evaluate())
        precacheImage((element.widget as Image).image, element),
    ]);
  });
  await tester.pumpAndSettle();
}

Future<void> _completeIo(WidgetTester tester, Future<void> work) async {
  var complete = false;
  Object? failure;
  unawaited(
    work.then(
      (_) => complete = true,
      onError: (Object error) {
        failure = error;
        complete = true;
      },
    ),
  );
  for (var i = 0; i < 1000 && !complete; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(complete, isTrue);
  if (failure != null) throw failure!;
}

Future<void> _capture(WidgetTester tester, String name) async {
  final directory = Platform.environment['OPPORTUNITIES_ZOOM_CAPTURE_DIR'];
  if (directory == null || directory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$directory/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _Window extends WindowHostService {
  Future<void> Function()? beforeClose;
  @override
  void installCloseRequestHandler(Future<void> Function()? handler) =>
      beforeClose = handler;
  @override
  void removeCloseRequestHandler() => beforeClose = null;
  @override
  Future<bool> isMaximized() async => false;
  @override
  Future<void> setBottomInset(double inset) async {}
}

Future<void> _loadFonts() async {
  if (!Platform.isWindows) return;
  final windows = Platform.environment['WINDIR'] ?? r'C:\Windows';
  var sdk = File(Platform.resolvedExecutable).parent;
  while (!Directory(
    '${sdk.path}/bin/cache/artifacts/material_fonts',
  ).existsSync()) {
    if (sdk.parent.path == sdk.path) {
      throw StateError('Flutter fonts not found');
    }
    sdk = sdk.parent;
  }
  for (final family in <String, List<String>>{
    'Segoe UI': [
      '$windows/Fonts/segoeui.ttf',
      '$windows/Fonts/seguisb.ttf',
      '$windows/Fonts/segoeuib.ttf',
    ],
    'Georgia': ['$windows/Fonts/georgia.ttf', '$windows/Fonts/georgiab.ttf'],
    'Roboto': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-bold.ttf',
    ],
    'MaterialIcons': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ],
  }.entries) {
    final loader = FontLoader(family.key);
    for (final path in family.value) {
      loader.addFont(File(path).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}
