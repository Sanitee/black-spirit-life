import 'package:bdo_gathering_companion/src/ui/search_clear.dart';
import 'package:bdo_map_core/src/widgets/search_clear.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final map in [true, false]) {
    testWidgets(
      '${map ? "Map" : "Gathering"} quiet clear stays compact and usable',
      (tester) async {
        final text = TextEditingController(text: 'Corn');
        addTearDown(text.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: TextField(
                    controller: text,
                    decoration: InputDecoration(
                      suffixIcon: map
                          ? MapSearchClear(
                              controller: text,
                              onClear: text.clear,
                            )
                          : GatheringSearchClear(
                              controller: text,
                              onClear: text.clear,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final clear = find.byWidgetPredicate((w) => w is IconButton);
        expect(tester.getSize(clear), const Size(28, 28));
        expect(tester.widget<Icon>(find.byIcon(Icons.close)).size, 13);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(clear));
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Clear search'), findsNothing);
        await tester.tap(clear);
        await tester.pumpAndSettle();
        expect(text.text, isEmpty);
        expect(find.byIcon(Icons.close), findsNothing);
        expect(tester.takeException(), isNull);
        await mouse.removePointer();
      },
    );
  }
}
