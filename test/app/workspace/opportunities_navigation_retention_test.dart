import 'dart:async';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/window/window_host_service.dart';
import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_controller.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/application_test_harness.dart';

void main() {
  setUpAll(_loadFonts);
  testWidgets(
    'inactive Market and Exchanges keep inputs across unrelated switches',
    (tester) async {
      final fixture = await _mount(tester, size: const Size(1575, 987));
      final market = find.byType(MarketWorkspace, skipOffstage: false);
      final exchanges = find.byType(
        OpportunitiesWorkspace,
        skipOffstage: false,
      );
      final input = find.descendant(
        of: find.byKey(const ValueKey('market-browse-search')),
        matching: find.byType(TextField),
      );
      Future<void> go(String tab) async {
        await tester.tap(_tab(tab));
        await _settle(tester);
      }

      try {
        await go('market');
        expect(tester.widget<MarketWorkspace>(market).active, isTrue);
        final activeState = tester.state(market);
        await tester.enterText(input, 'Ash Timber');
        await _settle(tester);
        await go('planner');
        final marketPane = tester.widget<MarketWorkspace>(market);
        final exchangePane = tester.widget<OpportunitiesWorkspace>(exchanges);
        expect(marketPane.active, isFalse);
        expect(exchangePane.active, isFalse);
        await go('fish-map');
        expect(tester.widget<MarketWorkspace>(market), same(marketPane));
        expect(
          tester.widget<OpportunitiesWorkspace>(exchanges),
          same(exchangePane),
        );
        await go('opportunities');
        expect(tester.widget<OpportunitiesWorkspace>(exchanges).active, isTrue);
        await go('market');
        expect(tester.state(market), same(activeState));
        expect(tester.widget<MarketWorkspace>(market).active, isTrue);
        expect(tester.widget<TextField>(input).controller!.text, 'Ash Timber');
      } finally {
        await _dispose(tester, fixture);
      }
    },
  );

  testWidgets(
    'search rewards and activities, keep currency when returning from Planner',
    (tester) async {
      final fixture = await _mount(tester, size: const Size(1024, 750));
      final controller = fixture.controller;
      final input = find.descendant(
        of: find.byKey(const ValueKey('exchange-search')),
        matching: find.byType(EditableText),
      );
      try {
        await _settle(tester);
        await tester.enterText(input, 'Coelacanth');
        await _settle(tester);
        await tester.tap(
          find.byKey(const ValueKey('exchange-currency-wallet-768923')),
        );
        await _settle(tester);
        controller.change((p) => p.owned[controller.currency.id] = 100);
        await tester.tap(_tab('planner'));
        await _settle(tester);
        await tester.tap(_tab('opportunities'));
        await _settle(tester);
        expect(controller.currency.item.name, 'Plump Coelacanth');
        expect(controller.owned, 100);
        expect(controller.quotes, isEmpty);
        await _settle(tester);
        await tester.enterText(input, '');
        for (final label in ['All', 'Regular sources', 'Owned']) {
          expect(find.text(label), findsNothing);
        }
        await _settle(tester);
        expect(
          find.byKey(const ValueKey('exchange-currency-wallet-768923')),
          findsOneWidget,
        );
        await tester.enterText(input, 'Milk');
        await _settle(tester);
        expect(
          find.byKey(const ValueKey('exchange-currency-wallet-890061')),
          findsOneWidget,
        );
        await tester.enterText(input, 'no-currency-with-this-name');
        await _settle(tester);
        expect(find.text('No matching currencies'), findsOneWidget);
        expect(controller.currency.item.name, 'Plump Coelacanth');
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('exchange-search')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton && widget.tooltip == 'Clear search',
            ),
          ),
        );
        await _settle(tester);
        expect(controller.preferences.exchangeSearch, isEmpty);
        expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
        await tester.enterText(input, "Fairy's Breath");
        await _settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _settle(tester);
        expect(controller.currency.item.name, "Fairy's Breath");
      } finally {
        await _dispose(tester, fixture);
      }
    },
  );
}

Finder _tab(String name) => find.byKey(ValueKey('top-workspace-tab-$name'));

Future<_Fixture> _mount(
  WidgetTester tester, {
  Size size = const Size(700, 680),
}) async {
  configureApplicationTestSurface(tester, size);
  final harness = (await tester.runAsync(ApplicationTestHarness.create))!;
  await tester.runAsync(harness.disposeControllerOnly);
  await tester.runAsync(BdoResourceMapLoader.loadBundled);
  await tester.runAsync(BdoWorkerEconomicsLoader.loadBundled);
  await tester.runAsync(LodgingDataLoader.loadBundled);
  final rebound = harness.rebindControllerInCurrentZone();
  final client = MockClient(
    (request) async => http.Response('Offline test', 503),
  );
  final window = _Window();
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('navigation-capture'),
      child: MaterialApp(
        home: ThemeSpecScope(
          spec: RetainedThemeRegistry.resolve(backgroundId: 'standard-dark'),
          child: ApplicationWorkspace(
            bundle: rebound.bundle,
            marketGateway: const EmptyMarketGateway(),
            windowHost: window,
            fishMapWorkspace: const SizedBox.shrink(),
            enableBetaUpdates: false,
            enableOpportunityAutoCheck: false,
            resourceMapConfiguration: ResourceMapWorkspaceConfiguration(
              cacheDirectory: Directory(
                '${rebound.temporaryDirectory.path}/map-cache',
              ),
              tileHttpClient: client,
              showSourceNotice: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(_tab('opportunities'));
  await tester.pump();
  final controller = tester
      .widget<OpportunitiesWorkspace>(find.byType(OpportunitiesWorkspace))
      .controller;
  await _completeIo(tester, controller.ready);
  await _completeIo(tester, controller.calculationSettled);
  return _Fixture(rebound, controller, window, client);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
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

Future<void> _dispose(WidgetTester tester, _Fixture fixture) async {
  await _completeIo(tester, fixture.window.beforeClose!());
  await tester.pumpWidget(const SizedBox.shrink());
  await _completeIo(tester, fixture.harness.dispose());
  fixture.client.close();
  expect(tester.takeException(), isNull);
}

class _Fixture {
  _Fixture(this.harness, this.controller, this.window, this.client);
  final ApplicationTestHarness harness;
  final OpportunitiesController controller;
  final _Window window;
  final http.Client client;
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
