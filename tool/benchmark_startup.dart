// Opt-in profile probe. Every run uses a new synthetic profile, no real saved
// data, Fish process, update check or external network. Not the release entry.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/app.dart';
import 'package:bdo_craft_planner_flutter/app/application_bootstrap.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_data_service.dart';
import 'package:bdo_craft_planner_flutter/data/persistence/personal_data_location_service.dart';
import 'package:bdo_craft_planner_flutter/data/persistence/planner_state_repository.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../test/support/application_test_harness.dart';

Future<CatalogSnapshot> _legacyLoad() async {
  final source = await rootBundle.loadString('assets/data/app-data.json');
  return compute(_legacyParse, source);
}

CatalogSnapshot _legacyParse(String source) =>
    const BundledCatalogParser().parse(source);

Future<void> main() async {
  final reportPath = Platform.environment['BSL_STARTUP_REPORT'];
  final mode = Platform.environment['BSL_STARTUP_MODE'];
  if (!kProfileMode ||
      reportPath == null ||
      !['seed', 'legacy', 'bytes'].contains(mode)) {
    exit(64);
  }
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final network = _RejectNetwork();
  HttpOverrides.global = network;
  final scratch = await Directory.systemTemp.createTemp('bsl-opening-probe-');
  final timings = <ui.FrameTiming>[];
  void record(List<ui.FrameTiming> frames) => timings.addAll(frames);
  binding.addTimingsCallback(record);
  ApplicationBundle? bundle;
  var code = 0;
  try {
    if (mode == 'seed') {
      final fixture = await ApplicationTestHarness.create(
        backgroundId: SakuraNightGardenSpec.backgroundId,
        activeMode: CraftMode.processing,
      );
      fixture.bundle.controller.active.selectTarget("Ah'krad Crystal");
      fixture.bundle.controller.active.commitAmount('100');
      final seed = File('$reportPath.seed.json');
      await seed.writeAsString(
        const PlannerStateJsonCodec().encode(
          fixture.bundle.controller.documentSnapshot,
        ),
      );
      await fixture.dispose();
      await File(
        reportPath,
      ).writeAsString(jsonEncode({'seed': seed.path, 'synthetic': true}));
    } else {
      final seed = File(Platform.environment['BSL_STARTUP_SEED']!);
      final stateRoot = Directory('${scratch.path}/state');
      await stateRoot.create();
      await seed.copy(
        '${stateRoot.path}/${PlannerStateRepository.stateFileName}',
      );
      final watch = Stopwatch()..start();
      final catalogWatch = Stopwatch()..start();
      var catalogUs = 0;
      final pendingCatalog =
          (mode == 'legacy' ? _legacyLoad() : BundledDataService().load()).then(
            (value) {
              catalogUs = catalogWatch.elapsedMicroseconds;
              return value;
            },
          );
      final pending = const ApplicationBootstrapService().load(
        catalogFuture: pendingCatalog,
        pathPolicy: PlannerStatePathPolicy(
          applicationDirectory: stateRoot,
          legacyStateFile: File('${scratch.path}/no-legacy.json'),
          allowLegacyMigration: false,
        ),
        personalDataLocation: PersonalDataLocationService.fixed(stateRoot),
      );
      runApp(
        BdoCraftPlannerApp(
          applicationFuture: pending,
          marketGateway: const EmptyMarketGateway(),
          diagnosticDeferFishPrewarm: true,
          enableBetaUpdates: false,
          enableOpportunityAutoCheck: false,
          repeatFullSetupEveryApplicationVersion: false,
        ),
      );
      binding.scheduleFrame();
      await binding.endOfFrame;
      final firstLoadingFrameUs = watch.elapsedMicroseconds;
      bundle = await pending;
      final bootstrapUs = watch.elapsedMicroseconds;
      for (var i = 0; i < 2; i++) {
        binding.scheduleFrame();
        await binding.endOfFrame;
      }
      final contentFrameUs = watch.elapsedMicroseconds;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (network.attempts != 0) {
        throw StateError('Unexpected network creation');
      }
      await File(reportPath).writeAsString(
        jsonEncode({
          'profileMode': kProfileMode,
          'mode': mode,
          'catalogUs': catalogUs,
          'firstLoadingFrameUs': firstLoadingFrameUs,
          'bootstrapUs': bootstrapUs,
          'contentFrameUs': contentFrameUs,
          'frameBuildMaxUs': timings
              .map((f) => f.buildDuration.inMicroseconds)
              .fold(0, (a, b) => a > b ? a : b),
          'frameRasterMaxUs': timings
              .map((f) => f.rasterDuration.inMicroseconds)
              .fold(0, (a, b) => a > b ? a : b),
          'rssBytes': ProcessInfo.currentRss,
          'sourceSha256': bundle.catalog.sourceSha256,
          'networkAttempts': network.attempts,
          'personalProfilesAccessed': false,
          'fishPrewarmExcluded': true,
          'syntheticSavedProfile': true,
        }),
      );
    }
  } catch (error, stack) {
    code = 1;
    await File(
      reportPath,
    ).writeAsString(jsonEncode({'error': '$error', 'stack': '$stack'}));
  } finally {
    runApp(const SizedBox());
    binding.scheduleFrame();
    await binding.endOfFrame;
    await bundle?.controller.dispose();
    binding.removeTimingsCallback(record);
    await scratch.delete(recursive: true);
  }
  exit(code);
}

final class _RejectNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _NoNetworkClient(this);
}

final class _NoNetworkClient implements HttpClient {
  _NoNetworkClient(this.owner);
  final _RejectNetwork owner;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  String? userAgent;
  @override
  int? maxConnectionsPerHost;
  Future<HttpClientRequest> _deny() async {
    owner.attempts++;
    throw StateError('External network is disabled in this probe');
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => _deny();
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _deny();
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _deny();
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isSetter) return null;
    return super.noSuchMethod(invocation);
  }
}
