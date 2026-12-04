import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/window/window_host_service.dart';
import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/opportunities/exchange_models.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_item_actions.dart';
import 'package:bdo_craft_planner_flutter/features/opportunities/opportunities_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';

void main() {
  for (final openTab in [false, true]) {
    testWidgets(
      'startup market check stays in the background and closes safely '
      '${openTab ? 'after opening Opportunities' : 'without opening Opportunities'}',
      (tester) async {
        configureApplicationTestSurface(tester, const Size(1500, 940));
        final harness = await _createHarness(tester);
        final window = _RecordingWindowHost();
        final sessions = <_StartupMarketTransport>[];
        final plannerBefore = harness.bundle.controller.documentSnapshot;
        await tester.pumpWidget(
          _host(
            harness,
            window,
            autoCheck: true,
            serviceFactory: (region) {
              final transport = _StartupMarketTransport();
              sessions.add(transport);
              return OpportunityMarketService(
                region: region,
                quoteBatchSize: 1,
                transport: transport,
                concurrency: 1,
                requestSpacing: Duration.zero,
                requestTimeout: const Duration(minutes: 5),
              );
            },
          ),
        );
        expect(_topTab('planner'), findsOneWidget);
        expect(_opportunities(includeHidden: true), findsNothing);
        await _waitFor(
          tester,
          () => sessions.isNotEmpty && sessions.single.waitingForQuote,
        );
        expect(sessions, hasLength(1));
        expect(sessions.single.quoteIds, isNotEmpty);
        expect(_opportunities(includeHidden: true), findsNothing);

        if (openTab) {
          await tester.tap(_topTab('opportunities'));
          await tester.pump();
          final controller = tester
              .widget<OpportunitiesWorkspace>(_opportunities())
              .controller;
          await _completeIo(tester, controller.ready);
          expect(controller.scanning, isTrue);
          expect(controller.market.items, isNotEmpty);
          final cachedId = controller.market.items.keys.first;
          final cachedQuote = controller.market.items[cachedId];
          expect(cachedQuote!.basePrice, 1000);
          expect(cachedQuote.quoteFetchedAt, isNotNull);
          expect(cachedQuote.bookFetchedAt, isNull);

          await tester.tap(_withinOpportunities('Exchanges'));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(_topTab('planner'));
          await tester.pump();
          await tester.tap(_topTab('opportunities'));
          await tester.pump(const Duration(milliseconds: 500));
          expect(
            tester.widget<OpportunitiesWorkspace>(_opportunities()).controller,
            same(controller),
          );
          expect(controller.market.items[cachedId], same(cachedQuote));
          expect(controller.scanning, isTrue);
          expect(sessions, hasLength(1));
          expect(sessions.single.aborted, isFalse);
        }

        expect(window.beforeClose, isNotNull);
        await _completeIo(tester, window.beforeClose!());
        expect(sessions.single.aborted, isTrue);
        expect(sessions.single.closed, isTrue);
        expect(harness.bundle.controller.documentSnapshot, same(plannerBefore));
        await tester.pumpWidget(const SizedBox.shrink());
        expect(window.beforeClose, isNull);
        await _completeIo(tester, harness.dispose());
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'second tab is Exchanges, mounts lazily and leaves the planner intact',
    (tester) async {
      configureApplicationTestSurface(tester, const Size(1500, 940));
      final harness = await _createHarness(tester);
      final window = _RecordingWindowHost();
      final planner = harness.bundle.controller;
      final alchemy = planner.modes[CraftMode.alchemy]!;
      expect(alchemy.selectTarget('Clear Liquid Reagent'), isTrue);
      expect(alchemy.commitAmount('75'), isTrue);
      expect(alchemy.commitInventory('Wild Grass', '123'), isTrue);
      expect(alchemy.commitInventory('Sangpyeong Coin', '56'), isTrue);
      await tester.pump();
      final plannerBefore = planner.documentSnapshot;
      await tester.pumpWidget(_host(harness, window));
      await tester.pump();

      final topTabs = [
        'planner',
        'opportunities',
        'resource-map',
        'gathering',
        'fish-map',
      ];
      for (final tab in topTabs) {
        expect(_topTab(tab), findsOneWidget);
      }
      final tabPositions = topTabs
          .map((tab) => tester.getCenter(_topTab(tab)).dx)
          .toList();
      expect(tabPositions, orderedEquals([...tabPositions]..sort()));
      expect(_opportunities(includeHidden: true), findsNothing);

      await tester.tap(_topTab('opportunities'));
      await tester.pump();
      final controller = tester
          .widget<OpportunitiesWorkspace>(_opportunities())
          .controller;
      await _completeIo(tester, controller.ready);
      expect(controller.loading, isFalse);
      expect(controller.scanning, isFalse);
      expect(controller.quotes, isEmpty);
      expect(controller.market.items, isEmpty);
      final retainedElement = tester.element(_opportunities());
      final itemActions = OpportunityItemActionsScope.maybeOf(retainedElement);
      expect(itemActions?.resolveMapLookup, isNotNull);
      expect(itemActions?.openMapLookup, isNotNull);

      expect(controller.preferences.section, 'exchanges');
      controller.change((p) => p.section = 'best-use');
      expect(controller.preferences.section, 'exchanges');
      expect(_withinOpportunities('Crafting'), findsNothing);
      expect(_withinOpportunities('Best use'), findsNothing);
      await tester.pumpAndSettle();
      await tester.enterText(_input('exchange-search'), 'Sangpyeong');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('exchange-currency-sangpyeong')),
      );
      await tester.pumpAndSettle();
      expect(controller.currency.id, 'sangpyeong');
      expect(controller.owned, 56);
      await tester.enterText(_input('You have'), '0');
      await tester.pump();
      expect(controller.owned, 0);
      await tester.enterText(_input('You have'), '1234');
      await tester.pump();
      expect(_withinOpportunities('List for sale'), findsNothing);
      expect(_withinOpportunities('Current buyers'), findsNothing);
      expect(controller.exchangeSaleMode, ExchangeSaleMode.listing);
      expect(controller.owned, 1234);

      await tester.tap(_topTab('planner'));
      await tester.pump();
      expect(_opportunities(), findsNothing);
      expect(_opportunities(includeHidden: true), findsOneWidget);
      expect(planner.activeMode.value, CraftMode.alchemy);
      expect(alchemy.state.value.target, 'Clear Liquid Reagent');
      expect(alchemy.state.value.want, 75);
      expect(alchemy.state.value.inventory['Wild Grass'], 123);
      expect(planner.documentSnapshot, same(plannerBefore));

      await tester.tap(_topTab('opportunities'));
      await tester.pump();
      expect(tester.element(_opportunities()), same(retainedElement));
      expect(
        tester.widget<OpportunitiesWorkspace>(_opportunities()).controller,
        same(controller),
      );
      await tester.pumpAndSettle();
      expect(_inputText(tester, 'exchange-search'), 'Sangpyeong');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_inputText(tester, 'You have'), '1.234');
      expect(controller.exchangeSaleMode, ExchangeSaleMode.listing);
      expect(planner.documentSnapshot, same(plannerBefore));

      // Close immediately after an edit, before the settings debounce expires.
      await tester.enterText(_input('You have'), '4321');
      expect(window.beforeClose, isNotNull);
      await _completeIo(tester, window.beforeClose!());
      final saved = (await tester.runAsync(() async {
        final file = File(
          '${harness.bundle.stateRepository.paths.applicationDirectory.path}'
          '/opportunities/opportunities-settings.json',
        );
        return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      }))!;
      expect(saved['section'], 'exchanges');
      expect(saved['exchangeSearch'], 'Sangpyeong');
      expect(saved['exchangeSale'], controller.preferences.exchangeSale);
      expect((saved['owned'] as Map)[controller.currency.id], 4321);
      expect(planner.documentSnapshot, same(plannerBefore));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(window.beforeClose, isNull);
      await _completeIo(tester, harness.dispose());
    },
  );
}

Finder _topTab(String name) => find.byKey(ValueKey('top-workspace-tab-$name'));

Finder _opportunities({bool includeHidden = false}) =>
    find.byType(OpportunitiesWorkspace, skipOffstage: !includeHidden);

Finder _withinOpportunities(String label) =>
    find.descendant(of: _opportunities(), matching: find.text(label));

Finder _input(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

String _inputText(WidgetTester tester, String key) =>
    tester.widget<TextField>(_input(key)).controller!.text;

Future<ApplicationTestHarness> _createHarness(WidgetTester tester) async {
  final harness = (await tester.runAsync(ApplicationTestHarness.create))!;
  await tester.runAsync(harness.disposeControllerOnly);
  return harness.rebindControllerInCurrentZone();
}

Widget _host(
  ApplicationTestHarness harness,
  WindowHostService window, {
  bool autoCheck = false,
  OpportunityMarketService Function(String region)? serviceFactory,
}) => MaterialApp(
  home: ApplicationWorkspace(
    bundle: harness.bundle,
    marketGateway: const EmptyMarketGateway(),
    windowHost: window,
    fishMapWorkspace: const SizedBox.shrink(),
    enableBetaUpdates: false,
    enableOpportunityAutoCheck: autoCheck,
    opportunityMarketServiceFactory: serviceFactory,
  ),
);

// Alternate real I/O with fake-zone microtasks without advancing debounce time.
Future<void> _completeIo(WidgetTester tester, Future<void> work) async {
  var complete = false;
  Object? failure;
  StackTrace? stack;
  unawaited(
    work.then(
      (_) => complete = true,
      onError: (Object error, StackTrace trace) {
        failure = error;
        stack = trace;
        complete = true;
      },
    ),
  );
  for (var i = 0; i < 1500 && !complete; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(complete, isTrue, reason: 'Workspace I/O did not finish.');
  if (failure != null) Error.throwWithStackTrace(failure!, stack!);
  await tester.pump();
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 1500 && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(condition(), isTrue, reason: 'Startup market check did not begin.');
}

final class _StartupMarketTransport implements OpportunityMarketTransport {
  final quoteIds = <String>[];
  bool waitingForQuote = false;
  bool aborted = false;
  bool closed = false;

  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async {
    final id = '${(jsonDecode(body) as Map)['mainKey']}';
    if (uri.path.endsWith('GetBiddingInfoList')) {
      throw StateError('Background startup must not request order books.');
    }
    if (quoteIds.isNotEmpty) {
      waitingForQuote = true;
      await abortTrigger;
      aborted = true;
      throw const MarketFetchCancelledException();
    }
    quoteIds.add(id);
    return OpportunityHttpResponse(
      statusCode: 200,
      bytes: Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'resultCode': 0,
            'resultMsg': '$id-0-0-1000-100-500000-100-10000-1000-0|',
          }),
        ),
      ),
    );
  }

  @override
  void close() => closed = true;
}

class _RecordingWindowHost extends WindowHostService {
  Future<void> Function()? beforeClose;

  @override
  void installCloseRequestHandler(Future<void> Function()? handler) {
    beforeClose = handler;
  }

  @override
  void removeCloseRequestHandler() => beforeClose = null;

  @override
  Future<bool> isMaximized() async => false;

  @override
  Future<void> setBottomInset(double inset) async {}
}
