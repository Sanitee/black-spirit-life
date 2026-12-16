import 'dart:math' as math;
import 'dart:ui';

import 'package:bdo_craft_planner_flutter/visual/water/water_dynamics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sea = WaterDynamics(5531);
  test(
    'fall accelerates to contact and the small drops land under gravity',
    () {
      for (var i = 0; i < 120; i++) {
        final d = sea.drop(i);
        final a = d.falling(-.4), b = d.falling(-.2), c = d.falling(0);
        expect(c.dy + d.radius, closeTo(d.center.dy, .0001));
        expect(c.dy - b.dy, greaterThan(b.dy - a.dy));
        expect(c.dy - 2 * b.dy + a.dy, closeTo(.04 * Impact.gravity, .0001));
        final up = 289 + 5 * d.radius;
        final flight = Impact.flight(up);
        expect(Impact.height(up, flight), closeTo(0, .0001));
        expect(Impact.height(up, flight / 2), lessThan(d.center.dy - a.dy));
        expect(
          Impact.height(up, flight / 2),
          greaterThan(Impact.height(up, flight * .8)),
        );
      }
    },
  );

  test('showers vary and retain valid timing across a full day', () {
    final hits = <double>{};
    final gaps = <double>{};
    var min = double.infinity;
    for (var i = 0; i < 31000; i++) {
      final d = sea.drop(i);
      hits.add(d.center.dx);
      final gap = sea.drop(i + 1).hit - d.hit;
      min = math.min(min, gap);
      gaps.add(gap);
    }
    expect(hits.length, greaterThan(30990));
    expect(gaps.length, greaterThan(30000));
    expect(min, greaterThan(2));
    expect(sea.drop(1).center, isNot(const WaterDynamics(223).drop(1).center));
  });

  test(
    'bell propulsion always moves forward with distinct phases and no clock reset',
    () {
      final samples = <double>{};
      for (final id in [243, 14, 163, 39]) {
        for (final start in [0.0, 13.8, 977.0, 86400.0]) {
          var last = sea.beat(id, start);
          samples.add(last.phase % 1);
          for (var i = 1; i <= 360; i++) {
            final now = sea.beat(id, start + i / 60);
            expect(now.travel - last.travel, inInclusiveRange(0, .03));
            expect((now.squeeze - last.squeeze).abs(), lessThan(.07));
            expect(now.squeeze, inInclusiveRange(0, 1));
            last = now;
          }
        }
      }
      expect(samples.length, 16);
    },
  );

  test('the rim keeps folding after the top of the bell contracts', () {
    const open = JellyBell(0, 0, .24, .12);
    const contracting = JellyBell(1, .2, .24, .12);
    const folded = JellyBell(1, 1, .24, .12);
    expect(contracting.top, lessThan(open.top));
    expect(contracting.opening, lessThan(open.opening));
    expect(folded.opening, lessThan(contracting.opening));
    expect(folded.base, greaterThan(contracting.base));
    expect(folded.top, contracting.top);
    expect(folded.surface(1, 0).dx, folded.opening);
  });

  test('the projected bell stays closed and smooth as it swims', () {
    JellyBell at(double time) => JellyBell(
      sea.beat(243, time).squeeze,
      sea.beat(243, time - .185).squeeze,
      .21 + .07 * sea.drift(264, time * .16),
      .49 * sea.drift(284, time * .125),
    );
    for (final start in [0.0, 86400.0]) {
      var last = at(start);
      for (var i = 1; i <= 360; i++) {
        final bell = at(start + i / 60);
        expect(
          (bell.surface(1, 0) - bell.surface(1, 2 * math.pi)).distance,
          lessThan(1e-10),
        );
        expect(bell.surface(0, math.pi), Offset(0, bell.top));
        expect(
          bell.surface(1, math.pi / 2).dy,
          greaterThan(bell.surface(1, -math.pi / 2).dy),
        );
        for (final a in [0.0, 1.1, 3.9]) {
          expect(
            (bell.surface(1, a) - last.surface(1, a)).distance,
            lessThan(.025),
          );
        }
        last = bell;
      }
    }
  });

  test(
    'koi keep swimming smoothly across spline joints and revisit without retracing',
    () {
      final banks = List.generate(
        12,
        (i) =>
            const Offset(256, 256) + Offset.fromDirection(math.pi * i / 6, 146),
      );
      SwimTrail at(double t) => SwimTrail(sea, 1, banks, t, 1.93, .079, 29);
      for (final start in [0.0, 14.0, 86398.0]) {
        var last = at(start);
        for (var i = 1; i < 810; i++) {
          final now = at(start + i / 60);
          final move = now.head - last.head;
          expect(move.distance, inExclusiveRange(.001, 2.1));
          expect(math.cos(move.direction - now.heading(0)), greaterThan(.96));
          expect((now.behind(197) - last.behind(197)).distance, lessThan(2.2));
          last = now;
        }
      }
      expect((at(0).head - at(1.93 * 12).head).distance, greaterThan(1));
    },
  );

  test('the native pool reflection shader is bundled', () async {
    final shader = await FragmentProgram.fromAsset('shaders/stillwater.frag');
    final instance = shader.fragmentShader();
    addTearDown(instance.dispose);
    for (var i = 0; i < 9; i++) {
      instance.setFloat(i, 0);
    }
  });
}
