import 'dart:math' as math;
import 'dart:ui';

double smoothStep(double u) {
  final x = u.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

/// Index the random sequence by event, never by frame. Time can be sampled
/// anywhere (including in the past for the wake) without storing the run.
class WaterDynamics {
  const WaterDynamics(this.seed);
  final int seed;

  double sample(int lane, int i) {
    var a = (seed ^ (lane * 0x9e3779b9) ^ (i * 0x7f4a7c15)) & 0xffffffff;
    a = ((a ^ (a >> 16)) * 0x45d9f3b) & 0xffffffff;
    a = ((a ^ (a >> 16)) * 0x45d9f3b) & 0xffffffff;
    return (a ^ (a >> 16)) / 4294967296.0;
  }

  double drift(int lane, double t) {
    final i = t.floor();
    final a = sample(lane, i);
    return 2 * (a + (sample(lane, i + 1) - a) * smoothStep(t - i)) - 1;
  }

  static const interval = 2.86;
  Impact drop(int i) => Impact(
    .52 + interval * i + (i == 0 ? .1 : .79) * (sample(61, i) - .5),
    Offset(192 + 86 * sample(62, i), 266 + 38 * sample(63, i)),
    8.5 + 5 * sample(64, i),
    22 * drift(65, i.toDouble()),
  );

  double _phase(int id, double t) =>
      t * (.32 + .065 * sample(id, 141)) +
      sample(id, 66) +
      .18 * drift(id + 91, t * .22) +
      .061 * drift(id + 52, t * .46);

  double _squeeze(double u) =>
      smoothStep(u / .265) * (1 - smoothStep((u - .265) / .51));

  // The delayed rim only needs the contraction, not another travel curve.
  double squeezeAt(int id, double t) => _squeeze(_phase(id, t) % 1);

  /// Displacement per bell beat. The animal expels water quickly, then
  /// coasts while its bell fills. A small current moves the whole animal.
  BellBeat beat(int id, double t) {
    final q = _phase(id, t);
    final u = q % 1;
    final impulse =
        .20 * u +
        .57 * smoothStep((u - .055) / .39) +
        .23 * smoothStep((u - .24) / .76);
    return BellBeat(q.floor() + impulse, _squeeze(u), q);
  }
}

class BellBeat {
  const BellBeat(this.travel, this.squeeze, this.phase);
  final double travel, squeeze, phase;
}

/// The flexing margin follows the muscle contraction a little later.
/// Lengths are relative to the radius of a relaxed bell.
class JellyBell {
  const JellyBell(this.squeeze, this.margin, this.pitch, this.roll);
  final double squeeze, margin, pitch, roll;

  double get width => 1 - .126 * squeeze;
  double get height => .81 + .19 * squeeze;
  double get top => -.62 - .11 * squeeze;
  double get opening => width * (.975 - .134 * margin);
  double get base => top + height + .075 * margin;

  /// Project a meridian from apex to skirt, looking slightly up into the bell.
  Offset surface(double u, double angle) {
    final s = math.sin(u * math.pi / 2);
    final skirt = u * u * u * u;
    final radius = s * (width + (opening - width) * skirt);
    final a = angle - roll;
    final fringe =
        .023 * math.sin(15 * a + .68 * math.sin(3 * a)) +
        .012 * math.cos(8 * a + 1.8 * margin) +
        .006 * math.sin(31 * a - .7 * squeeze);
    return Offset(
      radius * math.cos(angle),
      top +
          height * (1 - math.cos(u * math.pi / 2)) +
          skirt * (.075 * margin + fringe * skirt) +
          radius * s * pitch * math.sin(angle),
    );
  }
}

class Impact {
  const Impact(this.hit, this.center, this.radius, this.wind);
  final double hit, radius, wind;
  final Offset center;
  // Illustration units in slow motion. Positive y points downwards.
  static const gravity = 1520.0;
  double get speed => 858 + radius * 8;
  Offset falling(double dt) =>
      center + Offset(wind * dt, -radius + dt * (speed + .5 * gravity * dt));
  static double flight(double upward) => 2 * upward / gravity;
  static double height(double upward, double dt) =>
      dt * (upward - .5 * gravity * dt);
}

/// Each waypoint has a unique index even on the next pass through this
/// part of the pond. A shared cruising pace keeps the pair spaced apart.
/// The body's joints sample the trail by distance, not time.
class SwimTrail {
  SwimTrail(
    WaterDynamics sea,
    int id,
    List<Offset> banks,
    double t,
    double interval,
    double phase,
    double spread,
  ) {
    final lane = 100 + id * 13;
    final clock =
        t / interval +
        banks.length * (phase + .14 * sea.drift(88, 0)) +
        .32 * sea.drift(lane, t / (interval * 2.7)) +
        .065 * sea.drift(lane + 1, t / interval) +
        -.137 * math.cos(1.47 * t + id) / interval;
    // Thrust precedes forward speed. A quieter tail during the glide.
    final surge = .47 * math.sin(t * 1.47 + id + .32);
    final drive = sea.drift(lane + 3, t * .295);
    power = (.51 + .24 * drive + .43 * surge).clamp(.05, .96);
    stroke = 1.92 * t + .67 * sea.drift(lane + 5, t * .29) + id * 2.47;
    final first = clock.floor() - 7;
    // Open cubic uniform spline. The four supporting points for a segment
    // are unchanged as the rolling window moves beyond the next knot.
    final p = List.generate(11, (k) {
      final i = first + k;
      return banks[i % banks.length] +
          Offset(
                sea.drift(lane + 7, i.toDouble()),
                sea.drift(lane + 8, i.toDouble()),
              ) *
              spread;
    });
    Offset at(double u) {
      final i = u.floor();
      final f = u - i, g = 1 - f;
      return (p[i - 1] * (g * g * g) +
              p[i] * (4 - 6 * f * f + 3 * f * f * f) +
              p[i + 1] * (4 - 6 * g * g + 3 * g * g * g) +
              p[i + 2] * (f * f * f)) /
          6;
    }

    final u = clock - first;
    final head = at(u);
    _path.add(head);
    _dist.add(0);
    ahead = at(u + .18) - head;
    for (var k = 1; k <= 96 && _dist.last < 212; k++) {
      final point = at(u - k / 16);
      _dist.add(_dist.last + (point - _path.last).distance);
      _path.add(point);
    }
  }

  final _path = <Offset>[];
  final _dist = <double>[];
  late final double power, stroke;
  late final Offset ahead;
  Offset get head => _path.first;

  Offset behind(double d) {
    if (d <= 0) return head - ahead * (d / ahead.distance);
    var a = 0, b = _dist.length - 1;
    while (b - a > 1) {
      final m = (a + b) ~/ 2;
      if (_dist[m] < d) {
        a = m;
      } else {
        b = m;
      }
    }
    return Offset.lerp(
      _path[a],
      _path[b],
      (d - _dist[a]) / (_dist[b] - _dist[a]),
    )!;
  }

  double heading(double d) => (behind(d - 4) - behind(d + 4)).direction;
}
