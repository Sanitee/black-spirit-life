import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/features/planner/planner.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'planner_review_projection_test.dart' as fixture;

void main() {
  setUpAll(loadNativePreviewFonts);
  final catalog = const BundledCatalogParser().parse(
    File('assets/data/app-data.json').readAsStringSync(),
  );
  for (final spec in RetainedThemeRegistry.themes) {
    for (final width in [916.0, 1180.0, 1360.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets('full section headings ${spec.id} $width $scale', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 1500);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final app = fixture.controller(
            catalog,
            CraftMode.alchemy,
            '[Party] Harmony Draught - Demihuman',
            10000,
          );
          addTearDown(app.dispose);
          final mode = app.active;
          for (var i = 0; i < 4; i++) {
            expect(mode.completeStep(mode.plan.value.steps.first), isTrue);
          }
          final before = app.documentSnapshot.toJson();
          await tester.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('capture'),
              child: AppOverlayCoordinatorHost(
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: spec.materialTheme(),
                  home: ThemeSpecScope(
                    spec: spec,
                    child: MediaQuery(
                      data: MediaQueryData(
                        size: Size(width, 1500),
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: Scaffold(
                        backgroundColor: spec.palette.canvas,
                        body: PlannerView(
                          controller: mode,
                          externalActions: PlannerExternalActions(
                            openRecipeBook: (_) {},
                            copyName: (_) async {},
                            checkPrices: (_) async =>
                                throw StateError('No live market'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final queueTitle = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == SectionHeader.titleKey &&
                w.data!.toLowerCase() == 'craft queue',
          );
          final needTitle = find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.key == SectionHeader.titleKey &&
                w.data!.toLowerCase() == 'need first',
          );
          final completed = find.byKey(
            const ValueKey('planner-completed-disclosure'),
          );
          final undo = find.byKey(const ValueKey('planner-undo-completion'));
          final restart = find.byKey(PlannerActionKeys.p07);
          expect(completed, findsOneWidget);
          expect(undo, findsOneWidget);
          for (final item in [
            queueTitle,
            needTitle,
            completed,
            undo,
            restart,
          ]) {
            final bounds = tester.getRect(item);
            expect(bounds.left, greaterThanOrEqualTo(0));
            expect(bounds.right, lessThanOrEqualTo(width + .1));
          }
          // Capture before checking ellipsis, so the old bug can be reproduced.
          final folder = Platform.environment['BSL_HEADER_CAPTURE'];
          if (folder != null) {
            for (final element in find.byType(Image).evaluate()) {
              await tester.runAsync(
                () => precacheImage((element.widget as Image).image, element),
              );
            }
            await tester.pumpAndSettle();
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            final bottom =
                [queueTitle, needTitle, completed, undo, restart]
                    .map((f) => tester.getRect(f).bottom)
                    .reduce((a, b) => a > b ? a : b) +
                170;
            await tester.runAsync(() async {
              final picture = await (boundary.debugLayer! as OffsetLayer)
                  .toImage(
                    Rect.fromLTWH(0, 0, width, bottom),
                    pixelRatio: 1.25,
                  );
              final bytes = await picture.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final file = File('$folder/${spec.id}-$width-$scale.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List());
              picture.dispose();
            });
          }
          for (final heading in [queueTitle, needTitle]) {
            expect(
              tester.renderObject<RenderParagraph>(heading).didExceedMaxLines,
              isFalse,
              reason: 'Section heading must remain fully readable',
            );
          }
          for (final action in [completed, undo, restart]) {
            expect(
              tester.getRect(queueTitle).overlaps(tester.getRect(action)),
              isFalse,
            );
          }
          final actionRects = [
            completed,
            undo,
            restart,
          ].map(tester.getRect).toList();
          for (var i = 0; i < actionRects.length; i++) {
            for (var j = i + 1; j < actionRects.length; j++) {
              expect(actionRects[i].overlaps(actionRects[j]), isFalse);
              if ((actionRects[i].top - actionRects[j].top).abs() < 1) {
                expect(
                  actionRects[i].center.dy,
                  closeTo(actionRects[j].center.dy, .5),
                );
              }
            }
          }
          expect(tester.takeException(), isNull);
          expect(app.documentSnapshot.toJson(), before);
          await tester.tap(completed);
          await tester.pumpAndSettle();
          expect(app.documentSnapshot.toJson(), before);
          await tester.tap(completed);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}
