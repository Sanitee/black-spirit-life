import 'dart:convert';
import 'dart:io';

import 'package:bdo_craft_planner_flutter/app_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows runner is locked to the public application identity', () {
    expect(AppIdentity.productName, 'Black Spirit Life');
    expect(
      AppIdentity.displayName,
      AppIdentity.localBeta ? 'Black Spirit Life - Beta' : 'Black Spirit Life',
    );
    final packageVersion = RegExp(
      r'^version:\s*([^+\s]+)(?:\+[^\s]+)?\s*$',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(packageVersion, isNotNull);
    expect(AppIdentity.applicationVersion, packageVersion!.group(1));
    expect(AppIdentity.inProcessBetaUpdatesEnabled, isFalse);
    expect(AppIdentity.releaseChannel, 'win-x64-stable');
    expect(AppIdentity.installerPackageId, 'BlackSpiritLife.App');
    expect(AppIdentity.stateDirectoryName, 'Black Spirit Life');
    expect(AppIdentity.localCacheDirectoryName, 'Black Spirit Life');
    expect(AppIdentity.windowsExecutableName, 'BlackSpiritLife.exe');
    expect(AppIdentity.windowsUpdaterHelperName, 'BlackSpiritLifeUpdater.exe');
    expect(
      AppIdentity.installerPackageId,
      isNot(AppIdentity.localCacheDirectoryName),
    );

    final cmake = File('windows/CMakeLists.txt').readAsStringSync();
    final runner = File('windows/runner/main.cpp').readAsStringSync();
    final resources = File('windows/runner/Runner.rc').readAsStringSync();

    expect(cmake, contains('project(black_spirit_life LANGUAGES CXX)'));
    expect(cmake, contains('set(BINARY_NAME "BlackSpiritLife")'));
    expect(runner, contains('L"${AppIdentity.displayName}"'));
    expect(
      resources,
      contains('VALUE "ProductName", "${AppIdentity.productName}"'),
    );
    expect(
      resources,
      contains(
        'VALUE "OriginalFilename", "${AppIdentity.windowsExecutableName}"',
      ),
    );
  });

  test('Beta shares Live saves while only public builds run the updater', () {
    const trial = bool.fromEnvironment('BSL_MARKET_TRIAL');
    const beta = bool.fromEnvironment('BSL_LOCAL_BETA');
    expect(AppIdentity.outOfProcessBetaUpdatesEnabled, !trial && !beta);
    expect(AppIdentity.isolatedProfile, trial && !beta);
    if (beta) {
      final runner = File('windows/runner/main.cpp').readAsStringSync();
      final instance = File(
        'windows/runner/single_instance.cpp',
      ).readAsStringSync();
      final cmake = File('windows/runner/CMakeLists.txt').readAsStringSync();
      expect(cmake, contains(base64Encode(utf8.encode('BSL_LOCAL_BETA=true'))));
      expect(cmake, contains('BSL_LOCAL_BETA=1 BSL_MARKET_TRIAL=1'));
      expect(runner, contains('kLocalBetaIdentity'));
      expect(instance, contains('identity_ == kLocalBetaIdentity'));
      expect(
        runner,
        contains('#if BSL_MARKET_TRIAL && !defined(BSL_LOCAL_BETA)'),
      );
      expect(
        runner,
        contains('#if !BSL_MARKET_TRIAL || defined(BSL_LOCAL_BETA)'),
      );
      expect(runner, isNot(contains('BSL Local Beta')));
      expect(AppIdentity.profileFolder, 'BSL Local Beta');
    } else if (trial) {
      final runner = File('windows/runner/main.cpp').readAsStringSync();
      expect(runner, contains('BlackSpiritLife.MarketTrial.v13'));
      expect(runner, contains('BSL Lantern 9 Trial 20261222'));
      expect(runner, contains('Black Spirit Life - Lantern 9 Trial'));
    }
  });

  test('The private profile refuses a mixed or public environment', () {
    const base =
        'C:\\Fixtures\\Tester\\AppData\\Local\\${AppIdentity.profileFolder}';
    const paths = {
      'BSL_DOCUMENTS_DIR': '$base\\Data',
      'LOCALAPPDATA': '$base\\Local',
      'APPDATA': '$base\\Roaming',
    };
    expect(AppIdentity.hasPrivatePaths(paths), isTrue);
    for (final key in paths.keys) {
      expect(AppIdentity.hasPrivatePaths({...paths}..remove(key)), isFalse);
      expect(
        AppIdentity.hasPrivatePaths({
          ...paths,
          key: r'C:\Fixtures\Tester\Documents',
        }),
        isFalse,
      );
    }
  });

  test('Windows icon contains every required shell size', () {
    final bytes = File(
      'windows/runner/resources/app_icon.ico',
    ).readAsBytesSync();
    expect(bytes.length, greaterThan(6));
    expect(bytes[0], 0);
    expect(bytes[1], 0);
    expect(bytes[2], 1);
    expect(bytes[3], 0);
    final count = bytes[4] | (bytes[5] << 8);
    expect(count, 9);
    final sizes = <int>{};
    for (var index = 0; index < count; index++) {
      final offset = 6 + index * 16;
      final width = bytes[offset] == 0 ? 256 : bytes[offset];
      final height = bytes[offset + 1] == 0 ? 256 : bytes[offset + 1];
      expect(height, width);
      expect(bytes[offset + 2], 0);
      expect(bytes[offset + 3], 0);
      sizes.add(width);
    }
    expect(sizes, <int>{16, 20, 24, 32, 40, 48, 64, 128, 256});
  });
}
