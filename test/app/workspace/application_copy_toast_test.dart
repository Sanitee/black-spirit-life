import 'dart:io';

import 'package:bdo_craft_planner_flutter/app/workspace/application_copy_toast.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/application_test_harness.dart';
import '../../support/native_preview_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) setUpAll(loadNativePreviewFonts);
  for (final spec in [
    StandardSpec.theme,
    IlluminatedLedgerSpec.theme,
    SakuraNightGardenSpec.theme,
  ]) {
    testWidgets(
      '${spec.id} ribbon attaches to title bar and draws after arriving',
      (tester) async {
        configureApplicationTestSurface(
          tester,
          const Size(1200, 752),
          disableAnimations: false,
        );
        var dismissed = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ApplicationCopyToastOverlay(
                message: 'GitHub prices applied',
                region: 'EU',
                spec: spec,
                standardSettings: const StandardVisualSettings(),
                onDismissed: () => dismissed = true,
              ),
            ),
          ),
        );
        final surface = find.byKey(ApplicationCopyToastKeys.surface);
        final top = spec.geometry.titleStripHeight;
        final start = tester.getRect(surface);
        expect(start.bottom, lessThanOrEqualTo(top));
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.getRect(surface).top, inExclusiveRange(start.top, top));
        await tester.pump(const Duration(milliseconds: 220));
        expect(tester.getRect(surface).top, top);
        expect(tester.getRect(surface).center.dx, 600);
        expect(tester.getSize(surface).width, lessThan(350));
        expect(surface.hitTestable(), findsNothing);
        expect(find.text('EU'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 2200));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.getRect(surface).top, inExclusiveRange(start.top, top));
        expect(dismissed, isFalse);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.getRect(surface).bottom, closeTo(top, .01));
        await tester.pump(const Duration(milliseconds: 1));
        expect(dismissed, isTrue);
      },
    );
  }
}
