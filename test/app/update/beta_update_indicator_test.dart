import 'dart:async';

import 'package:bdo_craft_planner_flutter/app/update/beta_update.dart';
import 'package:bdo_craft_planner_flutter/app/update/beta_update_indicator.dart';
import 'package:bdo_craft_planner_flutter/visual/foundations/theme_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/standard/standard_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('stays hidden when updates are not configured', (tester) async {
    final fixture = _Fixture(source: '');
    addTearDown(fixture.dispose);

    await tester.pumpWidget(_host(fixture.controller));

    expect(find.byKey(BetaUpdateIndicator.buttonKey), findsNothing);
  });

  testWidgets('sidebar offer is keyboard and semantics actionable', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    var calls = 0;
    await tester.pumpWidget(
      _host(
        fixture.controller,
        onUpdateNow: () async {
          calls++;
        },
      ),
    );
    fixture.emit(
      const BetaUpdateSnapshot(
        phase: BetaUpdatePhase.available,
        targetVersion: '1.2.3',
      ),
    );
    await tester.pump();
    expect(find.text('Update available'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Version 1.2.3.*restarts automatically')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, 1);
    semantics.dispose();
  });

  testWidgets(
    'the same loop continues across progress and honors reduced motion and offstage',
    (tester) async {
      final fixture = _Fixture();
      addTearDown(fixture.dispose);
      await tester.pumpWidget(_host(fixture.controller));
      fixture.emit(const BetaUpdateSnapshot(phase: BetaUpdatePhase.available));
      await tester.pump();
      final art = find.byKey(BetaUpdateIndicator.iconKey);
      final element = tester.element(art);
      String asset() =>
          (tester.widget<Image>(art).image as AssetImage).assetName;
      expect(asset(), BetaUpdateIndicator.loop);
      fixture.emit(
        const BetaUpdateSnapshot(
          phase: BetaUpdatePhase.downloading,
          preparing: true,
        ),
      );
      await tester.pump();
      expect(identical(element, tester.element(art)), isTrue);
      expect(asset(), BetaUpdateIndicator.loop);
      expect(find.text('Preparing update'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      for (final reduced in [true, false]) {
        await tester.pumpWidget(
          _host(
            fixture.controller,
            disableAnimations: reduced,
            tickerEnabled: reduced,
          ),
        );
        expect(asset(), BetaUpdateIndicator.still);
      }
      await tester.pumpWidget(_host(fixture.controller));
      expect(asset(), BetaUpdateIndicator.loop);
    },
  );

  testWidgets('short bay keeps a readable action at large text sizes', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.dispose);
    await tester.pumpWidget(
      _host(
        fixture.controller,
        height: 48,
        textScaler: const TextScaler.linear(1.8),
      ),
    );
    fixture.emit(const BetaUpdateSnapshot(phase: BetaUpdatePhase.available));
    await tester.pump();
    expect(find.text('Update now'), findsOneWidget);
    expect(find.byKey(BetaUpdateIndicator.iconKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows progress without accepting another click', (tester) async {
    final fixture = _Fixture();
    var updateCalls = 0;
    addTearDown(fixture.dispose);

    await tester.pumpWidget(
      _host(fixture.controller, onUpdateNow: () async => updateCalls += 1),
    );
    fixture.emit(
      const BetaUpdateSnapshot(
        phase: BetaUpdatePhase.downloading,
        progress: .70,
        sizeBytes: 12000000,
        downloadedBytes: 5000000,
        targetVersion: '0.1.0-beta.6',
      ),
    );
    await tester.pump();

    expect(find.text('5.0 / 12.0 MB'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      5 / 12,
    );
    expect(find.byKey(BetaUpdateIndicator.progressKey), findsOneWidget);
    expect(
      tester.widget<InkWell>(find.byKey(BetaUpdateIndicator.buttonKey)).onTap,
      isNull,
    );
    expect(updateCalls, 0);
  });

  testWidgets('ready is actionable and applying is visible but disabled', (
    tester,
  ) async {
    final fixture = _Fixture();
    var updateCalls = 0;
    addTearDown(fixture.dispose);

    await tester.pumpWidget(
      _host(fixture.controller, onUpdateNow: () async => updateCalls += 1),
    );
    fixture.emit(
      const BetaUpdateSnapshot(
        phase: BetaUpdatePhase.ready,
        targetVersion: '0.1.0-beta.6',
      ),
    );
    await tester.pump();
    expect(find.text('Ready to restart'), findsOneWidget);
    await tester.tap(find.byKey(BetaUpdateIndicator.buttonKey));
    await tester.pump();
    expect(updateCalls, 1);

    fixture.emit(
      const BetaUpdateSnapshot(
        phase: BetaUpdatePhase.applying,
        targetVersion: '0.1.0-beta.6',
      ),
    );
    await tester.pump();
    expect(find.text('Restarting'), findsOneWidget);
    expect(
      tester.widget<InkWell>(find.byKey(BetaUpdateIndicator.buttonKey)).onTap,
      isNull,
    );
  });

  testWidgets('ignores a second activation while the first is pending', (
    tester,
  ) async {
    final fixture = _Fixture();
    final pending = Completer<void>();
    var updateCalls = 0;
    addTearDown(() async {
      if (!pending.isCompleted) pending.complete();
      await fixture.dispose();
    });

    await tester.pumpWidget(
      _host(
        fixture.controller,
        onUpdateNow: () async {
          updateCalls += 1;
          await pending.future;
        },
      ),
    );
    fixture.emit(const BetaUpdateSnapshot(phase: BetaUpdatePhase.available));
    await tester.pump();

    await tester.tap(find.byKey(BetaUpdateIndicator.buttonKey));
    await tester.pump();
    await tester.tap(
      find.byKey(BetaUpdateIndicator.buttonKey),
      warnIfMissed: false,
    );
    expect(updateCalls, 1);

    pending.complete();
    await tester.pump();
  });
}

Widget _host(
  BetaUpdateController controller, {
  bool disableAnimations = false,
  bool tickerEnabled = true,
  double width = 202,
  double height = 340,
  TextScaler textScaler = TextScaler.noScaling,
  Future<void> Function()? onUpdateNow,
}) {
  const spec = StandardSpec.theme;
  return MaterialApp(
    theme: spec.materialTheme(),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 600),
        disableAnimations: disableAnimations,
        textScaler: textScaler,
      ),
      child: ThemeSpecScope(
        spec: spec,
        child: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: TickerMode(
              enabled: tickerEnabled,
              child: SizedBox(
                width: width,
                height: height,
                child: BetaUpdateIndicator(
                  controller: controller,
                  onUpdateNow: onUpdateNow ?? () async {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Fixture {
  _Fixture({String source = r'C:\private-feed'}) {
    service = _IndicatorService();
    controller = BetaUpdateController(service: service, source: source);
  }

  late final _IndicatorService service;
  late final BetaUpdateController controller;

  void emit(BetaUpdateSnapshot snapshot) => service.emit(snapshot);

  Future<void> dispose() async {
    controller.dispose();
    await service.dispose();
  }
}

class _IndicatorService implements BetaUpdateService {
  final StreamController<BetaUpdateSnapshot> _controller =
      StreamController<BetaUpdateSnapshot>.broadcast(sync: true);

  @override
  Stream<BetaUpdateSnapshot> get snapshots => _controller.stream;

  void emit(BetaUpdateSnapshot snapshot) => _controller.add(snapshot);

  @override
  Future<BetaUpdateSnapshot> currentStatus() async =>
      const BetaUpdateSnapshot();

  @override
  Future<BetaUpdateSnapshot> checkForUpdates(String source) async =>
      const BetaUpdateSnapshot(phase: BetaUpdatePhase.checking);

  @override
  Future<BetaUpdateSnapshot> downloadUpdate() async =>
      const BetaUpdateSnapshot(phase: BetaUpdatePhase.downloading);

  @override
  Future<BetaUpdateSnapshot> restartAndApply() async =>
      const BetaUpdateSnapshot(phase: BetaUpdatePhase.applying);

  @override
  Future<void> dispose() => _controller.close();
}
