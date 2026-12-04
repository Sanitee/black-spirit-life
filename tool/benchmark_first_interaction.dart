// Opt-in isolated profile-mode probe. Uses only a newly created synthetic
// temporary profile and an in-memory market transport. Never opens the app's
// saved profile or starts Fishing/Map native services.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/workspace/application_workspace.dart';
import 'package:bdo_craft_planner_flutter/data/market/shared_market_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/shell/shell.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../test/support/application_test_harness.dart';
import '../test/support/choice_market_transport.dart';

Future<void> main() async {
  final reportPath = Platform.environment['BSL_FIRST_FRAME_REPORT'];
  if (!kProfileMode || reportPath == null || reportPath.isEmpty) exit(64);
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final forbiddenNetwork = _RejectNetwork();
  HttpOverrides.global = forbiddenNetwork;
  final timings = <ui.FrameTiming>[];
  binding.addTimingsCallback(timings.addAll);
  final samples = <Map<String, Object?>>[];
  var code = 0;
  try {
    final setup = Stopwatch()..start();
    final fixture = await ApplicationTestHarness.create(
      backgroundId: SakuraNightGardenSpec.backgroundId,
      activeMode: CraftMode.processing,
    );
    final app = fixture.bundle.controller;
    app.active.selectTarget("Ah'krad Crystal");
    app.active.commitAmount('100');
    final transport = ChoiceMarketTransport();
    final broker = SharedMarketRepository(
      transport: transport,
      requestSpacing: Duration.zero,
    );
    final catalogReadyMs = setup.elapsedMilliseconds;
    Future<void> frame() async {
      binding.scheduleFrame();
      await binding.endOfFrame.timeout(const Duration(seconds: 5));
    }

    Future<void> phase(String name, VoidCallback action) async {
      final start = developer.Timeline.now;
      final watch = Stopwatch()..start();
      action();
      await frame();
      final first = watch.elapsedMicroseconds;
      for (var i = 0; i < 18; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await frame();
      }
      samples.add({
        'phase': name,
        'start': start,
        'end': developer.Timeline.now,
        'firstFrameUs': first,
      });
    }

    await phase(
      'initial-planner',
      () => runApp(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          scrollBehavior: const AppScrollBehavior(),
          theme: SakuraNightGardenSpec.theme.materialTheme(),
          home: ThemeSpecScope(
            spec: SakuraNightGardenSpec.theme,
            child: ApplicationWorkspace(
              bundle: fixture.bundle,
              sharedMarket: broker,
              enableBetaUpdates: false,
              enableOpportunityAutoCheck: false,
              fishMapWorkspace: const SizedBox(),
              diagnosticDeferFishPrewarm: true,
            ),
          ),
        ),
      ),
    );
    for (var round = 0; round < 3; round++) {
      if (round == 1) await Future<void>.delayed(const Duration(seconds: 2));
      for (final destination in [
        ShellDestination.inventory,
        ShellDestination.appearance,
        ShellDestination.data,
        ShellDestination.planner,
      ]) {
        final route = switch (destination) {
          ShellDestination.inventory => 'inventory',
          ShellDestination.appearance => 'appearance',
          ShellDestination.data => 'data',
          _ => 'plan',
        };
        await phase(
          '$round-${destination.name}',
          () => app.active.navigate(route),
        );
      }
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    final rows = samples.map((sample) {
      final frames = timings.where((timing) {
        final start = timing.timestampInMicroseconds(ui.FramePhase.buildStart);
        return start >= (sample['start'] as int) &&
            start <= (sample['end'] as int);
      }).toList();
      final builds =
          frames.map((frame) => frame.buildDuration.inMicroseconds).toList()
            ..sort();
      final rasters =
          frames.map((frame) => frame.rasterDuration.inMicroseconds).toList()
            ..sort();
      return {
        ...sample,
        'frames': frames.length,
        'buildMaxUs': builds.isEmpty ? null : builds.last,
        'rasterMaxUs': rasters.isEmpty ? null : rasters.last,
        'buildP50Us': builds.isEmpty ? null : builds[builds.length ~/ 2],
        'rasterP50Us': rasters.isEmpty ? null : rasters[rasters.length ~/ 2],
      };
    }).toList();
    if (forbiddenNetwork.attempts != 0) {
      throw StateError('Unexpected external network creation');
    }
    await File(reportPath).writeAsString(
      jsonEncode({
        'profileMode': kProfileMode,
        'totalMs': setup.elapsedMilliseconds,
        'catalogReadyMs': catalogReadyMs,
        'samples': rows,
        'imageCacheBytes': PaintingBinding.instance.imageCache.currentSizeBytes,
        'imageCacheCount': PaintingBinding.instance.imageCache.currentSize,
        'networkAttempts': forbiddenNetwork.attempts,
        'personalProfilesAccessed': false,
        'fixture': fixture.temporaryDirectory.path,
      }),
    );
    runApp(const SizedBox());
    await frame();
    await broker.close();
    await fixture.disposeControllerOnly();
  } catch (error, stack) {
    code = 1;
    await File(reportPath).writeAsString(
      jsonEncode({
        'error': '$error',
        'stack': '$stack',
        'personalProfilesAccessed': false,
      }),
    );
  }
  binding.removeTimingsCallback(timings.addAll);
  await Future<void>.delayed(const Duration(milliseconds: 100));
  exit(code);
}

final class _RejectNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('External network is disabled in this isolated probe');
  }
}
