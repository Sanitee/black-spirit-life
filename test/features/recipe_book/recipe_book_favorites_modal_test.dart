import 'dart:io';
import 'dart:ui' as ui;

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/data/catalog/bundled_catalog_parser.dart';
import 'package:bdo_craft_planner_flutter/domain/models/catalog_models.dart';
import 'package:bdo_craft_planner_flutter/domain/models/craft_mode.dart';
import 'package:bdo_craft_planner_flutter/domain/state/state_copy.dart';
import 'package:bdo_craft_planner_flutter/features/recipe_book/recipe_book.dart';
import 'package:bdo_craft_planner_flutter/shared/overlays/anchored_popover.dart';
import 'package:bdo_craft_planner_flutter/visual/visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/native_preview_fonts.dart';
import 'recipe_book_favorites_identity_test.dart'
    show favoritesFixture, favoritesBook, harmony, party;
import 'recipe_book_scroll_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CatalogSnapshot catalog;
  setUpAll(() async {
    await loadNativePreviewFonts();
    catalog = const BundledCatalogParser().parse(
      File('assets/data/app-data.json').readAsStringSync(),
    );
  });
  for (final spec in [
    SakuraNightGardenSpec.theme,
    IlluminatedLedgerSpec.theme,
    StandardSpec.theme,
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('${spec.id} favorites search clear and stars at $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1440, 960);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final initial = favoritesFixture();
        final app = PlannerApplicationController(
          catalog: catalog,
          initialState: initial.copyWith(
            alchemy: initial.alchemy.copyWith(
              favoriteRecipes: [harmony, party],
            ),
          ),
          saveState: (state) async => state,
          saveDebounce: Duration.zero,
        );
        addTearDown(app.dispose);
        final book = favoritesBook(app, CraftMode.processing);
        addTearDown(book.dispose);
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('favorites-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: spec.materialTheme(),
              builder: (context, child) => ThemeSpecScope(
                spec: spec,
                child: MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: AppOverlayCoordinatorHost(child: child!),
                ),
              ),
              home: Scaffold(
                body: RecipeBookModal(
                  controller: book,
                  onClose: () {},
                  onActivated: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final search = find.descendant(
          of: find.byKey(RecipeBookKeys.r03Search),
          matching: find.byType(TextField),
        );
        await tester.enterText(search, 'Harmony Draught');
        await tester.pumpAndSettle();
        await _capture(tester, '${spec.id}-$scale-search');
        // Follow the user's exact sequence: clear a cross-category search,
        // then turn on Favorites. Capture before asserting to preserve failures.
        await tester.tap(find.byKey(RecipeBookKeys.r03ClearSearch));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(RecipeBookKeys.r04FavoritesOnly));
        await tester.pumpAndSettle();
        await _capture(tester, '${spec.id}-$scale-favorites');
        expect(
          book.snapshot.entries.map((e) => e.name),
          unorderedEquals([harmony, party]),
        );
        expect(book.snapshot.entries.every((e) => e.favorite), isTrue);
        expect(find.text('2 favorites'), findsOneWidget);
        final star = find.byKey(RecipeBookKeys.r12Favorite(harmony));
        expect(star, findsOneWidget);
        final modal = tester.getRect(find.byKey(RecipeBookKeys.modal));
        final bounds = tester.getRect(star);
        expect(modal.contains(bounds.center), isTrue);
        expect(tester.takeException(), isNull);
        await tester.tap(star);
        await tester.pumpAndSettle();
        expect(book.snapshot.entries.single.name, party);
        expect(find.text('1 favorites'), findsOneWidget);
        await tester.tap(find.byKey(RecipeBookKeys.r04FavoritesOnly));
        await tester.enterText(search, harmony);
        await tester.pumpAndSettle();
        expect(
          book.snapshot.entries.where((e) => e.name == harmony),
          hasLength(1),
        );
        await revealBookControl(
          tester,
          find.byKey(RecipeBookKeys.r12Favorite(harmony)),
        );
        await tester.tap(find.byKey(RecipeBookKeys.r12Favorite(harmony)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(RecipeBookKeys.r04FavoritesOnly));
        await tester.tap(find.byKey(RecipeBookKeys.r03ClearSearch));
        await tester.pumpAndSettle();
        expect(
          book.snapshot.entries.map((e) => e.name),
          unorderedEquals([harmony, party]),
        );
        expect(app.active.state.value.target, initial.processing.target);
        expect(app.active.state.value.inventory, initial.processing.inventory);
        expect(
          app.active.state.value.completedSteps,
          initial.processing.completedSteps,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  final path = Platform.environment['BSL_FAVORITES_CAPTURE'];
  if (path == null) return;
  final root = find.byKey(const ValueKey('favorites-capture'));
  final context = tester.element(root);
  final images = tester
      .widgetList<Image>(find.byType(Image))
      .map((w) => w.image)
      .toSet();
  await tester.runAsync(
    () => Future.wait(images.map((image) => precacheImage(image, context))),
  );
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(root);
  await tester.runAsync(() async {
    final image = await (boundary.debugLayer! as OffsetLayer).toImage(
      Offset.zero & boundary.size,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(path).create(recursive: true);
    await File('$path/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
