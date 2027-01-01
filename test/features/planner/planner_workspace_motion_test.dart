import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/appearance/appearance_actions.dart';

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/choice_market_transport.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final capture = Platform.environment['BSL_BOOK_REVIEW'];
  if (Platform.isWindows) {
    setUpAll(() async {
      await loadNativePreviewFonts();
      final icons = FontLoader('BSLProcessing')
        ..addFont(
          File(
            'assets/fonts/processing.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      await icons.load();
    });
  }
  const mode = CraftMode.cooking;
  testWidgets(
    'Done, Undo and Appearance follow motion settings',
    (t) async {
      configureApplicationTestSurface(
        t,
        const Size(1580, 980),
        disableAnimations: false,
      );
      final theme = WaterThemes.koiRain;
      final h = (await t.runAsync(
        () => ApplicationTestHarness.create(
          backgroundId: theme.id,
          activeMode: mode,
        ),
      ))!;
      final modeC = h.bundle.controller.active;
      modeC.selectTarget('Pickled Vegetables');
      final market = SharedMarketRepository(
        transport: ChoiceMarketTransport(),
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

      Future<void> tap(Finder f) async {
        await t.tap(f);
        await settle();
      }

      Finder keyed(String key) => find.byKey(ValueKey(key));

      Future<void> start(String key, String animation) async {
        await t.tap(keyed(key));
        await t.pump();
        await t.pump(const Duration(milliseconds: 144));
        expect(keyed(animation), findsOneWidget);
      }

      Future<void> reduce(bool value) async {
        t.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: value);
        await t.pump();
        await t.pump();
      }

      const flight = 'planner-item-flight';
      const reveal = 'appearance-theme-reveal';
      const done = 'P08:Vinegar';
      const undo = 'planner-undo-completion';
      const confirm = 'planner-undo-confirm';
      const appearance = 'lantern-appearance';
      const sakura = 'A02:sakura-night-garden';
      const koi = 'A02:koi-rain';
      const planner = 'top-workspace-tab-planner';
      try {
        await settle();
        await tap(keyed(planner));
        await start(done, flight);
        expect(modeC.canUndoCompletion(), isTrue);
        expect(keyed('planner-completed-preview:Vinegar'), findsOneWidget);
        await tap(keyed(undo));
        await start(confirm, flight);
        expect(keyed('planner-queue-icon:Vinegar'), findsOneWidget);
        expect(modeC.canUndoCompletion(), isFalse);
        await settle();
        expect(keyed(flight), findsNothing);
        await tap(keyed(appearance));
        await start(sakura, reveal);
        await start(koi, reveal);
        await snap('interrupted');
        await reduce(true);
        expect(keyed(reveal), findsNothing);
        await t.tap(keyed(sakura));
        await t.pump();
        expect(keyed(reveal), findsNothing);
        expect(
          modeC.contentState.value.appearance.background,
          'sakura-night-garden',
        );
        await settle();
        await snap('theme-reduced');
        await tap(keyed(planner));
        await t.tap(keyed(done));
        await t.pump();
        await t.pump(const Duration(milliseconds: 90));
        expect(modeC.canUndoCompletion(), isTrue);
        expect(keyed(flight), findsNothing);
        await settle();
        await snap('queue-reduced');
        await tap(keyed(undo));
        await tap(keyed(confirm));
        await reduce(false);
        await start(done, flight);
        await reduce(true);
        expect(keyed(flight), findsNothing);
        await tap(keyed(undo));
        await tap(keyed(confirm));
        t.view.physicalSize = const Size(1160, 820);
        t.platformDispatcher.textScaleFactorTestValue = 1.25;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await reduce(false);
        await settle();
        await start(done, flight);
        await t.pump(const Duration(milliseconds: 65));
        await snap('queue-small');
        await settle();
        expect(keyed(flight), findsNothing);
        await tap(keyed(appearance));
        const ledger = 'A02';
        await start(ledger, reveal);
        await snap('theme-small');
        await t.pump(const Duration(milliseconds: 975));
        expect(keyed(reveal), findsOneWidget);
        await t.pump(const Duration(milliseconds: 1200));
        await settle();
        expect(keyed(reveal), findsNothing);
        await start(sakura, reveal);
        t.view.physicalSize = const Size(1250, 850);
        await t.pump();
        await t.pump();
        expect(keyed(reveal), findsNothing);
        await settle();
        modeC.updateState(
          (s) => s.copyWith(
            appearance: AppearanceActions.transition(s.appearance, 'off'),
          ),
        );
        await settle();
        await t.tap(keyed(ledger));
        await t.pump();
        expect(keyed(reveal), findsNothing);
        await tap(keyed(planner));
        await tap(keyed(undo));
        await t.tap(keyed(confirm));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        expect(keyed(flight), findsNothing);
        expect(modeC.canUndoCompletion(), isFalse);
        await settle();
      } finally {
        await t.pumpWidget(const SizedBox.shrink());
        await settle();
        await market.close();
        await t.runAsync(h.dispose);
      }
    },
    skip: !studioTrial,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
