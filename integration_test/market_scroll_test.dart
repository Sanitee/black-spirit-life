import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_data_service.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/catalog_repository.dart';
import 'package:bdo_craft_planner_flutter/data/market/market_activity_archive.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_cache_store.dart';
import 'package:bdo_craft_planner_flutter/data/opportunities/opportunity_market_service.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _logicalSize = Size(1200, 752);
const _crystal = 'JIN Dawn Crystal - Accuracy';
final _now = DateTime.now().toUtc();

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'scroll Market graphs and Treasure crafts',
    (tester) async {
      expect(
        kProfileMode,
        isTrue,
        reason: 'Timing evidence must be native profile mode.',
      );
      final previousHttp = HttpOverrides.current;
      final networkGuard = _RejectHttp();
      HttpOverrides.global = networkGuard;
      final directory = await Directory.systemTemp.createTemp(
        'bsl-offline-profile-',
      );
      final catalog = await BundledDataService().load();
      ModeState modeState(CraftMode mode, String target) => ModeState(
        target: target,
        want: 1000,
        bonusTarget: target,
        market: MarketState(),
        appearance: AppearanceSettings.sakuraDefaultsFor(mode),
        alchemyMastery: 1900,
        cookingMastery: 1900,
        processingMastery: 1900,
      );
      final app = PlannerApplicationController(
        catalog: catalog,
        initialState: PlannerState(
          applicationVersion: 'isolated-offline-profile',
          lastSuccessfulWriteUtc: _now,
          activeMode: CraftMode.cooking,
          alchemy: modeState(CraftMode.alchemy, 'Pure Powder Reagent'),
          cooking: modeState(CraftMode.cooking, 'Balenos Meal'),
          processing: modeState(CraftMode.processing, _crystal),
          processingYields: const {},
          marketTax: MarketTax(),
        ),
        saveState: (state) async {
          return state;
        },
      );
      final cache = OpportunityMarketCacheStore(
        directory: directory,
        utcNow: () => _now,
      );
      final transport = _MarketTransport();
      final broker = SharedMarketRepository(
        cacheStore: cache,
        transport: transport,
        utcNow: () => _now,
        concurrency: 2,
        quoteBatchSize: 200,
        requestSpacing: const Duration(milliseconds: 85),
      );
      final archive = _FixtureArchive();
      try {
        await tester.pumpWidget(
          _host(
            MarketWorkspace(
              app: app,
              catalog: CatalogRepository(catalog),
              market: broker,
              active: true,
              activityArchive: archive,
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder button) async {
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pump(const Duration(milliseconds: 100));
        }

        await tap(find.widgetWithText(TextButton, 'Browse'));
        await tap(find.widgetWithText(TextButton, 'Manual'));
        for (final m in ['stock', 'sales']) {
          await tap(find.byKey(ValueKey('market-graph-toggle-$m')));
        }
        await Future<void>.delayed(const Duration(seconds: 3));
        final chartModes = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<MarketGraphPainter>()
            .where((p) => (p.data[p.mode] as List).whereType<num>().length > 1)
            .map((p) => p.mode)
            .toSet();
        expect(chartModes, containsAll(['price', 'stock', 'sales']));
        Future<void> scroll(String name, String scrollKey) async {
          final findScroll = find
              .descendant(
                of: find.byKey(ValueKey(scrollKey)),
                matching: find.byType(Scrollable),
              )
              .first;
          final pos = tester.state<ScrollableState>(findScroll).position;
          final cursor = tester.getCenter(findScroll);
          final historyBefore = archive.keys.toSet();
          for (var trial = 0; trial < 2; trial++) {
            final before = pos.pixels;
            double travelled = 0;
            await binding.watchPerformance(() async {
              for (var i = 0; i < 80; i++) {
                await tester.sendEventToBinding(
                  PointerScrollEvent(
                    position: cursor,
                    kind: PointerDeviceKind.mouse,
                    scrollDelta: Offset(0, i < 60 ? 75 : -75),
                  ),
                );
                await Future<void>.delayed(const Duration(milliseconds: 20));
                travelled = math.max(travelled, (pos.pixels - before).abs());
              }
            }, reportKey: '${name}_$trial');
            expect(travelled, greaterThan(2300));
            binding.reportData!['${name}_distance_$trial'] = travelled;
            await Future<void>.delayed(const Duration(milliseconds: 900));
          }
          if (name == 'browse') {
            expect(archive.keys.toSet().difference(historyBefore), isNotEmpty);
          }
          expect(tester.takeException(), isNull);
        }

        await scroll('browse', 'calm-market-scroll');
        await tap(find.widgetWithText(TextButton, 'Treasure crafts'));
        await tester.pumpAndSettle();
        expect(find.text('204 recipes · Most craftable first'), findsOneWidget);
        await scroll('treasure', 'treasure-scroll');
        binding.reportData!['archiveItems'] = archive.keys.toSet().length;
        binding.reportData!['marketRequests'] = transport.requests;
        expect(networkGuard.attempts, 0);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await broker.close();
        await app.dispose();
        await directory.delete(recursive: true);
        HttpOverrides.global = previousHttp;
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

Widget _host(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: SakuraNightGardenSpec.theme.materialTheme(),
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Center(
      child: SizedBox.fromSize(
        size: _logicalSize,
        child: MediaQuery(
          data: const MediaQueryData(size: _logicalSize),
          child: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: child,
          ),
        ),
      ),
    ),
  ),
);

class _RejectHttp extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (uri, proxyHost, proxyPort) {
      // watchPerformance itself opens the local Dart VM instrumentation
      // WebSocket. Permit only that loopback connection, never market HTTP.
      if (uri.host != '127.0.0.1' &&
          uri.host != '::1' &&
          uri.host != 'localhost') {
        attempts++;
        throw StateError('External HTTP is prohibited in the offline profile.');
      }
      return Socket.startConnect(
        uri.host == 'localhost' ? InternetAddress.loopbackIPv4 : uri.host,
        uri.port,
      );
    };
    return client;
  }
}

class _MarketTransport implements OpportunityMarketTransport {
  int requests = 0;
  @override
  Future<OpportunityHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
    Future<void>? abortTrigger,
  }) async {
    final price = 1000 + ++requests;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final payload = jsonDecode(body) as Map;
    final id = payload['mainKey'];
    final result = uri.path.endsWith('GetMarketPriceInfo')
        ? List.generate(90, (i) => 1000 + i).join('-')
        : payload['searchResult'] is String
        ? (payload['searchResult'] as String)
              .split(',')
              .map((id) => '$id-10000-$price-123456')
              .join('|')
        : uri.path.endsWith('GetBiddingInfoList')
        ? '$price-10000-5|'
        : '$id-0-0-$price-10000-123456-50-20000-$price-1780000000|';
    return OpportunityHttpResponse(
      statusCode: 200,
      bytes: Uint8List.fromList(
        utf8.encode(jsonEncode({'resultCode': 0, 'resultMsg': result})),
      ),
    );
  }

  @override
  void close() {}
}

class _FixtureArchive extends MarketActivityArchive {
  final keys = <SharedMarketKey>[];
  @override
  Future<Map<SharedMarketKey, List<MarketActivitySample>>> fetch(
    Set<SharedMarketKey> batch,
    MarketCancellationToken token, {
    MarketActivityConnection? connection,
  }) async {
    keys.addAll(batch);
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    return {
      for (final key in batch)
        key: [
          for (var i = 90; i >= 0; i--)
            (
              at: today.subtract(Duration(days: i)),
              stock: i % 9,
              price: 1401 - i,
              total: 400 - 3 * i,
            ),
        ],
    };
  }
}
