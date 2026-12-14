import 'dart:ui';

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:bdo_map_core/src/engine/map_camera_flight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const start = BdoMapCamera(center: BdoMapPoint.zero, zoom: 8);
  MapCameraFlight trip(BdoMapCamera end) => MapCameraFlight(
    from: start,
    to: end,
    viewport: const Size(1200, 800),
    source: BdoTileSource.workermanCommunity,
  );

  test('nearby farms pan at the current zoom without a pulse', () {
    const end = BdoMapCamera(center: BdoMapPoint(2000, 4000), zoom: 8);
    final flight = trip(end);
    expect(flight.at(0), same(start));
    expect(flight.at(.5).center, const BdoMapPoint(1000, 2000));
    expect(flight.at(.5).zoom, 8);
    expect(flight.at(1), same(end));
  });

  test('distant sites pull back smoothly and land without overshooting', () {
    const end = BdoMapCamera(center: BdoMapPoint(900000, 100000), zoom: 7);
    final flight = trip(end);
    expect(flight.at(.5).zoom, lessThan(end.zoom));
    expect(flight.duration.inMilliseconds, lessThanOrEqualTo(740));
    var last = start;
    for (var i = 1; i <= 100; i++) {
      final current = flight.at(i / 100);
      expect(current.center.x, greaterThan(last.center.x));
      expect(current.center.y, greaterThan(last.center.y));
      expect(current.zoom.isFinite, isTrue);
      last = current;
    }
    expect(last, same(end));
  });

  test('zooming at the same location does not drift', () {
    const end = BdoMapCamera(center: BdoMapPoint.zero, zoom: 4);
    final halfway = trip(end).at(.5);
    expect(halfway.center, start.center);
    expect(halfway.zoom, closeTo(6, 1e-8));
  });
}
