import 'package:bdo_craft_planner_flutter/app/window/app_title_bar.dart';
import 'package:bdo_craft_planner_flutter/visual/components/studio_finish.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  if (!studioTrial) return;
  testWidgets('page changes move one live surface and respect reduced motion', (
    t,
  ) async {
    const key = ValueKey('body');
    Future<void> page(int id, {bool reduced = false, bool enabled = true}) =>
        t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: StudioEntrance(
                page: id,
                enabled: enabled,
                child: const SizedBox(key: key),
              ),
            ),
          ),
        );
    final body = find.byKey(key);
    await page(1);
    expect(t.getTopLeft(body).dy, greaterThan(0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(body).dy, 0);
    final original = t.element(body);
    await page(2);
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getTopLeft(body).dy, inExclusiveRange(0, 12));
    await page(3, reduced: true);
    expect(t.getTopLeft(body).dy, 0);
    await page(4, enabled: false);
    expect(t.getTopLeft(body).dy, 0);
    expect(t.element(body), same(original));
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'selection light moves independently of the labelled hit targets',
    (t) async {
      const labels = ['Planner', 'Market', 'Fish Map'];
      Future<void> draw(int selected) => t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppTitleTabStrip(
              showAllLabels: true,
              tabs: [
                for (var i = 0; i < labels.length; i++)
                  AppTitleTab(
                    tabKey: ValueKey(labels[i]),
                    label: labels[i],
                    icon: Icons.map_outlined,
                    selected: selected == i,
                    onPressed: () {},
                  ),
              ],
            ),
          ),
        ),
      );
      final light = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter is StudioTabLight,
      );
      double center() =>
          (t.widget<CustomPaint>(light).foregroundPainter! as StudioTabLight)
              .band
              .center
              .dx;
      await draw(0);
      await t.pumpAndSettle();
      final rects = [
        for (final name in labels) t.getRect(find.byKey(ValueKey(name))),
      ];
      final first = center();
      await draw(2);
      await t.pump(const Duration(milliseconds: 80));
      final middle = center();
      for (var i = 0; i < labels.length; i++) {
        final tab = find.byKey(ValueKey(labels[i]));
        expect(tab.hitTestable(), findsOneWidget);
        expect(t.getRect(tab), rects[i]);
      }
      await t.pumpAndSettle();
      expect(middle, inExclusiveRange(first, center()));
      expect(center(), closeTo(rects.last.center.dx, 1));
    },
  );
}
