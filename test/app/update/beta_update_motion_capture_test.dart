import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/update/beta_update.dart';
import 'package:bdo_craft_planner_flutter/app/update/beta_update_indicator.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/foundations/theme_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/illuminated_ledger/ledger_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/sakura_night_garden/sakura_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/standard/standard_spec.dart';
import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(_loadFonts);
  for (final entry in <String, ThemeSpec>{
    'sakura': SakuraNightGardenSpec.theme,
    'standard': StandardSpec.theme,
    'ledger': IlluminatedLedgerSpec.theme,
    for (final spec in WaterThemes.all) spec.id: spec,
  }.entries) {
    testWidgets(
      '${entry.key} spirit moves in the bay and stays still with reduced motion',
      (tester) async {
        tester.view.physicalSize = const Size(1566, 991);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (!entry.value.isWater) {
          await const AssetImage(BetaUpdateIndicator.loop).evict();
        }
        final service = _MotionService();
        final controller = BetaUpdateController(service: service, source: '');
        addTearDown(() async {
          controller.dispose();
          await service.dispose();
        });
        await tester.pumpWidget(_host(controller, entry.value));
        await tester.pumpAndSettle();
        final nav = find.byKey(WorkspaceShellKeys.navigation);
        final footer = find.byKey(ShellActionKeys.modeSelector);
        final navBounds = tester.getRect(nav);
        final footerBounds = tester.getRect(footer);
        controller.showTestUpdate(currentVersion: 'test');
        await tester.pump();
        final art = find.byKey(BetaUpdateIndicator.iconKey);
        final action = find.byKey(BetaUpdateIndicator.buttonKey);
        expect(
          tester.getRect(art).top,
          greaterThanOrEqualTo(navBounds.bottom - .01),
        );
        expect(
          tester.getRect(action).bottom,
          lessThanOrEqualTo(footerBounds.top + .01),
        );
        Future<void> advance(int frames) async {
          for (var i = 0; i < frames; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 35)),
            );
            await tester.pump(const Duration(milliseconds: 40));
          }
        }

        await advance(12);
        final rest = await _capture(tester, '${entry.key}-offer');
        await advance(15);
        final later = await _capture(tester, '${entry.key}-later');
        expect(later, isNot(orderedEquals(rest)));
        expect(tester.getRect(nav), navBounds);
        expect(tester.getRect(footer), footerBounds);
        await tester.pumpWidget(
          _host(controller, entry.value, reducedMotion: true),
        );
        await advance(3);
        final still = await _capture(tester, '${entry.key}-reduced');
        await advance(3);
        expect(
          await _capture(tester, '${entry.key}-reduced-later'),
          orderedEquals(still),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Widget _host(
  BetaUpdateController controller,
  ThemeSpec spec, {
  bool reducedMotion = false,
}) => MaterialApp(
  theme: spec.materialTheme(),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(1566, 991),
      disableAnimations: reducedMotion,
    ),
    child: ThemeSpecScope(
      spec: spec,
      child: Scaffold(
        backgroundColor: spec.palette.canvas,
        body: Padding(
          padding: const EdgeInsets.only(top: 44),
          child: WorkspaceShell(
            mode: CraftMode.alchemy,
            destination: ShellDestination.planner,
            onModeChanged: (_) {},
            onDestinationChanged: (_) {},
            instrument: BetaUpdateIndicator(
              controller: controller,
              onUpdateNow: () async {},
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    ),
  ),
);

Future<Uint8List> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(WorkspaceShellKeys.sidebar),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!.buffer.asUint8List();
      final dir = Platform.environment['BSL_UPDATE_CAPTURE_DIR'];
      if (dir != null) {
        await Directory(dir).create(recursive: true);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$dir/$name.png').writeAsBytes(png!.buffer.asUint8List());
      }
      return data;
    } finally {
      image.dispose();
    }
  }))!;
}

Future<void> _loadFonts() async {
  var sdk = File(Platform.resolvedExecutable).parent;
  while (!Directory(
    '${sdk.path}/bin/cache/artifacts/material_fonts',
  ).existsSync()) {
    if (sdk.path == sdk.parent.path) {
      throw StateError('Flutter fonts not found');
    }
    sdk = sdk.parent;
  }
  final win = Platform.environment['WINDIR'] ?? 'C:/Windows';
  for (final family in <String, List<String>>{
    'Segoe UI': [
      '$win/Fonts/segoeui.ttf',
      '$win/Fonts/seguisb.ttf',
      '$win/Fonts/segoeuib.ttf',
    ],
    'Georgia': ['$win/Fonts/georgia.ttf', '$win/Fonts/georgiab.ttf'],
    'Roboto': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-regular.ttf',
      '${sdk.path}/bin/cache/artifacts/material_fonts/roboto-bold.ttf',
    ],
    'MaterialIcons': [
      '${sdk.path}/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ],
  }.entries) {
    final loader = FontLoader(family.key);
    for (final file in family.value) {
      loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}

class _MotionService implements BetaUpdateService {
  final events = StreamController<BetaUpdateSnapshot>.broadcast(sync: true);
  @override
  Stream<BetaUpdateSnapshot> get snapshots => events.stream;
  @override
  Future<BetaUpdateSnapshot> currentStatus() async =>
      const BetaUpdateSnapshot();
  @override
  Future<BetaUpdateSnapshot> checkForUpdates(String source) async =>
      throw StateError('No real checks in visual tests');
  @override
  Future<BetaUpdateSnapshot> downloadUpdate() async =>
      throw StateError('No real download in visual tests');
  @override
  Future<BetaUpdateSnapshot> restartAndApply() async =>
      throw StateError('No real apply in visual tests');
  @override
  Future<void> dispose() => events.close();
}
