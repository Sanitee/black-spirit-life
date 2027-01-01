import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/features/market/market_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/resource_map/resource_map_workspace.dart';
import 'package:bdo_craft_planner_flutter/features/shared/inventory_count_badge.dart';
import 'package:bdo_craft_planner_flutter/features/shared/market_count_badges.dart';
import 'package:bdo_craft_planner_flutter/features/shared/missing_count_badge.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../support/application_test_harness.dart';
import '../../support/choice_market_transport.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (Platform.isWindows) {
      await loadNativePreviewFonts();
      await (FontLoader(
        'BSLProcessing',
      )..addFont(rootBundle.load('assets/fonts/processing.otf'))).load();
    }
  });
  testWidgets(
    'Profile and its shortcut share Failstacks without navigating to Market',
    (t) async {
      final theme = WaterThemes.koiRain;
      configureApplicationTestSurface(t, const Size(1520, 948));
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(backgroundId: theme.id),
      ))!;
      final app = h.bundle.controller;
      app.active.setMarketRegion('eu');
      app.active.commitInventory('Essence of Devouring', '3');
      final transport = ChoiceMarketTransport()
        ..bookLevels.addAll({
          '65319': '1050000000-21-0',
          '65323': '200000000-5-0|270000000-8-0',
          '767102': '480000000-3-0',
          '767337': '1810000000-24-0',
          '767338': '510000000-0-6',
          '767346': '6000000000-1-0',
          '767347': '1250000000-8-0',
        });
      final market = SharedMarketRepository(
        transport: transport,
        requestSpacing: Duration.zero,
        orderBookRequestSpacing: Duration.zero,
      );
      final boundary = GlobalKey();
      final maps = ResourceMapWorkspaceConfiguration(
        cacheDirectory: Directory('${h.temporaryDirectory.path}/map-cache'),
        tileHttpClient: MockClient((_) async => http.Response('', 503)),
        showSourceNotice: false,
      );
      Finder key(String k) => find.byKey(ValueKey('devour-$k'));
      Finder inDialog(Finder f) =>
          find.descendant(of: key('calculator'), matching: f);
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 95));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 24)),
          );
        }
        expect(t.takeException(), isNull);
      }

      Future<void> snap(String name) async {
        final path = Platform.environment['BSL_DEVOUR_CAPTURE'];
        if (path == null) return;
        final layer =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await layer.toImage();
          final bytes = await image.toByteData(format: ImageByteFormat.png);
          await File(
            '$path/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> render(double scale) async {
        await t.pumpWidget(
          ThemeSpecScope(
            spec: theme,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme.materialTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: scale > 1,
                ),
                child: RepaintBoundary(key: boundary, child: child!),
              ),
              home: Scaffold(
                body: AppOverlayCoordinatorHost(
                  child: ApplicationWorkspace(
                    bundle: h.bundle,
                    sharedMarket: market,
                    marketGateway: const EmptyMarketGateway(),
                    enableOpportunityAutoCheck: false,
                    enableBetaUpdates: false,
                    resourceMapConfiguration: maps,
                    diagnosticDeferFishPrewarm: true,
                    fishMapWorkspace: const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
        await settle();
      }

      try {
        await render(1);
        // The local Beta starts on Planner. Exercise the cross-tab shortcut
        // from the same Market screen as the original trial.
        await t.tap(find.byKey(const ValueKey('top-workspace-tab-market')));
        await settle();
        final person = find.byKey(const ValueKey('lantern-profile'));
        final button = find.byKey(const ValueKey('profile-failstacks'));
        expect(find.text('Failstacks'), findsNothing);
        await snap('market-rail');
        await t.tap(person);
        await settle();
        expect(button.hitTestable(), findsOneWidget);
        expect(
          transport.requests.any((r) => r.ids.contains('767102')),
          isFalse,
        );
        await snap('profile');
        await t.tap(button);
        await settle();
        await snap('failstacks');
        expect(inDialog(find.byType(BuyCountBadge)), findsWidgets);
        expect(inDialog(find.byType(InventoryCountBadge)), findsWidgets);
        expect(inDialog(find.byType(MarketCountBadges)), findsNWidgets(2));
        expect(inDialog(find.text('Heating')), findsOneWidget);
        expect(inDialog(find.text('Devour in order')), findsOneWidget);
        await t.tap(find.text('Gains per use'));
        await settle();
        expect(find.text('+26  ·  +19'), findsOneWidget);
        await t.tap(find.text('Hide gains'));
        final position = t.getCenter(key('base'));
        await t.tap(find.text('Market & inventory'));
        await settle();
        expect(
          find.descendant(
            of: key('stock'),
            matching: find.byType(MarketCountBadges),
          ),
          findsNWidgets(5),
        );
        await snap('failstacks-stock');
        await t.enterText(key('held-65323'), '4');
        await settle();
        expect(t.testTextInput.hasAnyClients, isTrue);
        expect(app.active.state.value.inventory['Essence of Devouring'], 3);
        await t.enterText(key('base'), '99');
        await settle();
        expect(find.textContaining('100–349'), findsOneWidget);
        expect(t.getCenter(key('base')), position);
        await t.enterText(key('goal'), '350');
        await t.enterText(key('base'), '300');
        await settle();
        expect(find.textContaining('Available now up to +303'), findsOneWidget);
        await snap('failstacks-partial');
        await t.enterText(key('base'), '291');
        await t.enterText(key('goal'), '302');
        await settle();
        expect(find.text('+302'), findsOneWidget);
        await snap('failstacks-crossing');
        t.view.physicalSize = const Size(1160, 740);
        await render(1.5);
        await snap('failstacks-large');
        await t.tap(inDialog(find.byIcon(Icons.close)));
        await settle();
        expect(button.hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('data-failstacks-card')),
            matching: find.text('+291 → +302'),
          ),
          findsOneWidget,
        );
        await snap('profile-small');
        await t.tap(person);
        await settle();
        expect(button.hitTestable(), findsNothing);
        await t.tap(
          person,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await settle();
        expect(t.widget<TextField>(key('base')).controller!.text, '291');
        expect(t.widget<TextField>(key('goal')).controller!.text, '302');
        transport.bookLevels['767346'] = 'bad-data';
        await t.tap(inDialog(find.byKey(const ValueKey('market-region:na'))));
        await settle();
        expect(
          transport.requests.any(
            (r) => r.region == 'na' && r.ids.contains('767346'),
          ),
          isTrue,
        );
        expect(find.textContaining('Some prices are missing'), findsOneWidget);
        await t.tap(inDialog(find.byIcon(Icons.close)));
        await settle();
        expect(button.hitTestable(), findsNothing);
        await t.tap(find.byKey(const ValueKey('lantern-open')));
        await settle();
        await t.enterText(
          find.byKey(const ValueKey('lantern-input')),
          'failstacks',
        );
        await settle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle();
        expect(key('calculator'), findsNothing);
        expect(find.byKey(const ValueKey('lantern-search')), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle();
        await t.tap(
          person,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await settle();
        expect(key('calculator'), findsOneWidget);
        expect(t.widget<TextField>(key('base')).controller!.text, '291');
        await t.tap(inDialog(find.byIcon(Icons.close)));
        await settle();
        void expectTab(String tab) {
          final gate = find.byKey(ApplicationWorkspace.focusGateKey(tab));
          expect(t.widget<ExcludeFocus>(gate).excluding, isFalse);
        }

        expectTab('market');
        t.view.physicalSize = const Size(1520, 948);
        await render(1);
        for (final (tab, id) in const [
          ('planner', 'planner'),
          ('fish-map', 'fishMap'),
          ('resource-map', 'resourceMap'),
          ('gathering', 'gathering'),
        ]) {
          await t.tap(find.byKey(ValueKey('top-workspace-tab-$tab')));
          await settle();
          expectTab(id);
          await t.tap(
            person,
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await settle();
          expect(t.widget<TextField>(key('goal')).controller!.text, '302');
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await settle();
          expect(key('calculator'), findsNothing);
          expectTab(id);
        }
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await settle();
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip:
        !const bool.fromEnvironment('BSL_ATELIER_TRIAL') ||
        !previewMarketExchange,
  );
}
