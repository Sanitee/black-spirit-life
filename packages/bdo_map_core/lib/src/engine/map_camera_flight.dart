import 'dart:math' as math;
import 'dart:ui';

import '../model/map_geometry.dart';
import '../model/tile_source.dart';
import 'map_camera.dart';

/// A pan and zoom along an arc in (position, visible world span) space.
/// Long jumps pull back to show the journey. Close neighbours stay at the
/// same scale, and a zoom toward a pin does most of its travel early.
class MapCameraFlight {
  MapCameraFlight({
    required this.from,
    required this.to,
    required Size viewport,
    required BdoTileSource source,
  }) {
    final span = viewport.shortestSide / source.scaleForZoom(0);
    _start = span / math.pow(2, from.zoom);
    _end = span / math.pow(2, to.zoom);
    final distance = from.center.distanceTo(to.center);
    // Avoid a visible zoom pulse when panning within the current area.
    final travel = math.max(0.0, distance - .45 * math.max(_start, _end));
    final delta = _start - _end;
    final cosh = 1 + (travel * travel + delta * delta) / (2 * _start * _end);
    _length = math.log(cosh + math.sqrt(cosh * cosh - 1));
    final screens = distance / math.max(_start, _end);
    duration = Duration(
      milliseconds: (245 + 95 * _length + 100 * math.min(1, screens))
          .round()
          .clamp(245, 740),
    );
  }

  final BdoMapCamera from;
  final BdoMapCamera to;
  late final Duration duration;
  late final double _start;
  late final double _end;
  late final double _length;

  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;

  BdoMapCamera at(double t) {
    if (t <= 0) return from;
    if (t >= 1) return to;
    if (_length < 1e-6) {
      return BdoMapCamera(
        center: _center(t),
        zoom: lerpDouble(from.zoom, to.zoom, t)!,
      );
    }
    // Interpolate in hyperbolic distance so screen speed stays even as
    // the ground scale changes by several powers of two.
    final a = _sinh((1 - t) * _length) / _start;
    final b = _sinh(t * _length) / _end;
    final span = _sinh(_length) / (a + b);
    return BdoMapCamera(
      center: _center(b / (a + b)),
      zoom: from.zoom + math.log(_start / span) / math.ln2,
    );
  }

  BdoMapPoint _center(double t) => BdoMapPoint(
    lerpDouble(from.center.x, to.center.x, t)!,
    lerpDouble(from.center.y, to.center.y, t)!,
  );
}
