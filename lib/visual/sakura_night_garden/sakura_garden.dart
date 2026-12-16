part of 'sakura_motion.dart';

const _tau = 2 * pi;
double _smooth(double t) {
  final u = t.clamp(0.0, 1.0);
  return u * u * (3 - 2 * u);
}

double _air(double s) {
  final wave =
      .65 * sin(1.48 * s) +
      .29 * sin(2.18 * s + .24) +
      .083 * sin(3.43 * s + 1.6) +
      .28 * sin(.721 * s + 2.7);
  final gust = pow(.5 + .5 * cos(.727 * s + .35 * sin(.442 * s)), 7);
  return wave * (.74 + .225 * sin(.456 * s - .2)) +
      gust * (.61 + .28 * sin(2.41 * s));
}

double _n(dynamic n) => (n as num).toDouble();

/// A joint is anchored in the original painting's coordinates. The parent
/// carries the child, then its own two damped springs bend and twist it.
class _Joint {
  _Joint(List row, List<_Joint> bones)
    : parent = row[0] == -1 ? null : bones[row[0]],
      x = _n(row[1]),
      y = _n(row[2]),
      angle = _n(row[3]) * .70,
      role = row[4],
      phase = _n(row[5]),
      rate = _n(row[6]),
      sprite = _Sprite(row[7]);
  final _Joint? parent;
  final double x, y, angle, phase, rate;
  final int role;
  final _Sprite sprite;
  final Matrix4 matrix = Matrix4.identity();
  double yaw = 0, flex = 0, velocity = 0, twist = 0;

  void pose(double rx, double ry, double rz) {
    final p = parent;
    if (p == null) {
      matrix.setIdentity();
      matrix.setTranslationRaw(x, y, 0);
    } else {
      matrix.setFrom(p.matrix);
      matrix.translateByDouble(x - p.x, y - p.y, 0, 1);
    }
    matrix
      ..rotateZ(rz)
      ..rotateY(ry)
      ..rotateX(rx);
  }

  Offset point(List bud) => MatrixUtils.transformPoint(
    matrix,
    Offset(_n(bud[1]) - x, _n(bud[2]) - y),
  );

  void bend(double time, double dt) {
    final s = time - (1140 - y) * .00074 - x * .00021, k = phase;
    final flow = _air(s), cross = _air(s - .533 + .12 * sin(k));
    final tremor =
        .28 * sin(3.17 * s + k) +
        .18 * sin(4.46 * s + k * 1.72) +
        .091 * sin(6.11 * s - k);
    final flutter = role == 2
        ? .28 * sin(2.83 * s + k) +
              .081 * sin(5.83 * s - k) +
              .044 * sin(7.2 * s + k)
        : 0.0;
    final target =
        angle *
        switch (role) {
          0 => flow + .12 * tremor,
          1 => flow * .77 + tremor * .89 + .15 * cross,
          _ => .42 * flow + tremor + flutter,
        };
    final tilt =
        angle *
        const [.57, 1.18, 2.16][role] *
        (cross * .71 - .32 * sin(s * 1.9 + k) + tremor * .85 - .4 * flutter);
    final w = const [8.7, 10.0, 13.9][role] * rate;
    final damping = 2 * w * const [.81, .59, .48][role];
    velocity += ((target - yaw) * w * w - velocity * damping) * dt;
    twist += ((tilt - flex) * w * w - twist * damping) * dt;
    yaw += velocity * dt;
    flex += twist * dt;
    pose(flex * cos(k * .73), flex * sin(k * .73), yaw);
  }

  static List<_Joint> rig(List rows) {
    final result = <_Joint>[];
    for (final row in rows) {
      result.add(_Joint(row, result));
    }
    return result;
  }
}

class _Petal {
  _Petal(
    Random r,
    this.texture,
    this.width,
    this.life,
    this.start,
    this.slide, {
    this.depth = 0,
    this.age = 0,
    this.aloft = false,
    this.bud,
    bool rain = false,
  }) : phase = r.nextDouble() * _tau,
       phi = r.nextDouble() * _tau,
       omega = rain ? .76 + .57 * r.nextDouble() : 1.63 + 1.14 * r.nextDouble(),
       spin =
           (r.nextBool() ? 1 : -1) *
           (rain ? .35 + .56 * r.nextDouble() : .67 + .8 * r.nextDouble()),
       flips = rain ? .46 + .59 * r.nextDouble() : .8 + 1.6 * r.nextDouble(),
       sway = 19 + 34 * r.nextDouble(),
       fall = 91 + 47 * r.nextDouble(),
       slope = -15 + 28 * r.nextDouble();
  final int texture;
  final double width,
      life,
      slide,
      phase,
      phi,
      omega,
      spin,
      flips,
      sway,
      depth,
      fall,
      slope;
  final Offset start;
  final bool aloft;
  final List? bud;
  double age, x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;

  double flutter(double t) => omega * t + phase + .37 * sin(phi + t * 1.234);

  void drift(double dt, double clock, List<_Joint> branch) {
    age += dt;
    if (age < 0) return;
    if (age <= dt) {
      final source = bud;
      final joint = source == null ? null : branch[source[0]];
      final origin = joint == null ? start : joint.point(source!);
      x = origin.dx;
      y = origin.dy;
      vx = (x < 390 ? 1 : -1) * 19 + _air(clock) * 12;
      if (joint != null) vx += joint.velocity * (joint.y - y);
    }
    final f = flutter(age);
    final gust = _air(clock - x * .00172 - y * .00062) * .70;
    final lateral =
        slope +
        (sin(f) + .25 * sin(2.17 * f + .61)) * 83 +
        48 * gust +
        28 * sin(age * .84 + phi);
    final down =
        fall * (1 - .33 * cos(2 * f - .39) + .19 * sin(f + phi)) -
        .1 * lateral.abs();
    vx += (lateral - vx) * dt * 3.47;
    vy += (down - vy) * dt * 3.85;
    vz += (40 * sin(f + .7) + 28 * gust - vz) * dt * 2.7;
    x += vx * dt;
    y += vy * dt;
    z += vz * dt;
  }
}

class _Sprig {
  _Sprig(this.index, List parts) : bones = _Joint.rig(parts);
  final int index;
  final List<_Joint> bones;
  final events = <_Petal>[];
  double due = 0, rootY = 0;
  int emitted = 0;
  void pose(double t) {
    final s = t - .9 - .72 * index;
    final wave =
        .65 * _air(s) + .35 * _air(s - .52) + .48 * sin(1.11 * s + .28 * index);
    rootY = 4 + .7 * (6.3 * _air(s + .34) + 2.4 * sin(1.11 * s + .65));
    for (final j in bones) {
      final f = s - j.x * .00184;
      final local =
          .72 * _air(f) +
          .38 * sin(1.26 * f + j.phase * .22) +
          .23 * sin(2.42 * f + j.phase);
      final yaw =
          j.angle *
          (j.angle < .042
              ? .45 * wave + .46 * local
              : local + .45 * sin(2.14 * f + j.phase));
      final tilt =
          j.angle * (.85 * _air(f - .46) + .41 * sin(2.8 * f + j.phase));
      j.pose(tilt * .96, tilt * .62, yaw);
    }
  }

  void step(double t, List origins, Random r) {
    while (t >= due) {
      final i = ((emitted++) + index * 3) % 8;
      final top = i == 1 || i == 3 || i == 6;
      final List bud = origins[const [1, 0, 0, 3, 2, 1, 4, 0][i]];
      pose(due);
      final point = bones[bud[0]].point(bud);
      final life = top
          ? 4.05 + 1.2 * r.nextDouble()
          : 3.55 + 1.26 * r.nextDouble();
      events.add(
        _Petal(
          r,
          const [7, 2, 5, 0, 7, 5, 2, 7][i],
          8.5 + 4.8 * r.nextDouble(),
          life,
          top
              ? Offset(-105 + 97 * r.nextDouble(), -38 + 8 * r.nextDouble())
              : Offset(.25 * (point.dx - 12), .25 * (rootY + point.dy - 54)),
          top ? 18 + 41 * r.nextDouble() : -112 + 52 * r.nextDouble(),
          aloft: top,
          age: due,
        ),
      );
      due += 1.09 + .67 * r.nextDouble();
    }
    events.removeWhere((p) => t - p.age >= p.life);
    pose(t);
  }
}

class _Garden extends ChangeNotifier {
  _Garden(this.image, Map data, SakuraMotionSettings settings)
    : branch = _Joint.rig(data['branch']),
      buds = data['buds'],
      heads = data['heads'],
      sprigs = [_Sprig(0, data['sprig']), _Sprig(1, data['sprig'])],
      petals = [
        for (final List entry in data['petals'])
          _Sprite(entry[2], width: _n(entry[0]), height: _n(entry[1])),
      ] {
    apply(settings, 1);
    for (var i = 0; i < 10; i++) {
      loose.add(_release(i, -random.nextDouble() * 8));
    }
    for (var i = 0; i < 52; i++) {
      rain.add(_fresh(initial: true));
    }
    // Let petals settle in before the first frame. During warm-up the
    // branch only needs a pose at release points and the final second.
    for (var i = 0; i < 480; i++) {
      _branchStep(.02, settle: i < 430);
    }
    _stepHeads();
  }

  static Future<_Garden> load(
    ValueListenable<SakuraMotionSettings> settings,
  ) async {
    const path = 'assets/sakura/botanicals/sakura-motion';
    final data = jsonDecode(await rootBundle.loadString('$path.json')) as Map;
    final raw = await rootBundle.load('$path.png');
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(raw));
    try {
      final image = (await codec.getNextFrame()).image;
      return _Garden(image, data, settings.value);
    } finally {
      codec.dispose();
    }
  }

  final ui.Image image;
  final List<_Joint> branch;
  final List<_Sprig> sprigs;
  final List buds, heads;
  final List<_Sprite> petals;
  final random = Random();
  final rain = <_Petal>[], loose = <_Petal>[];
  final mesh = _Mesh();
  late final shader = ui.ImageShader(
    image,
    TileMode.clamp,
    TileMode.clamp,
    Matrix4.identity().storage,
    filterQuality: FilterQuality.low,
  );
  double speed = 0, scale = 0, density = 0, clock = 0, season = 9.6;

  _Petal _release(int i, double age) {
    final top = i % 5 == 0, near = i % 7 == 0;
    final List bud = buds[random.nextInt(buds.length)];
    final width = near
        ? 45 + 14 * random.nextDouble()
        : top
        ? 24 + 12 * random.nextDouble()
        : _n(bud[3]) * (.92 + .28 * random.nextDouble());
    final texture = width > 34
        ? 7
        : width > 23
        ? const [0, 2, 4, 5][i % 4]
        : const [0, 1, 2, 3, 6][i % 5];
    return _Petal(
      random,
      texture,
      width,
      21,
      Offset(155 + 527 * random.nextDouble(), -291 + 40 * random.nextDouble()),
      0,
      age: age,
      aloft: top,
      bud: top ? null : bud,
    );
  }

  _Petal _fresh({bool initial = false}) {
    final r = random.nextDouble;
    final depth = r(), life = 19.2 + 9.3 * r() + 3.2 * (1 - depth);
    return _Petal(
      random,
      depth > .78 ? 7 : const [0, 5, 4, 2, 7, 5, 2][random.nextInt(7)],
      9 + 9.8 * depth + 3.1 * r(),
      life,
      Offset(-65 + 1450 * r(), 0),
      (r() - .5) * 410,
      depth: depth,
      age: initial ? r() * life : 0,
      rain: true,
    );
  }

  void _branchStep(double dt, {bool settle = false}) {
    clock += dt;
    if (!settle || loose.any((p) => p.age <= 0 && p.age + dt >= 0)) {
      for (final joint in branch) {
        joint.bend(clock, dt);
      }
    }
    for (var i = 0; i < loose.length; i++) {
      final p = loose[i];
      p.drift(dt, clock, branch);
      if (p.y > 1265 || p.x > 932 || p.x < -162 || p.age > p.life) {
        loose[i] = _release(i, -.35 - 1.76 * random.nextDouble());
      }
    }
  }

  void _stepHeads() {
    for (final head in sprigs) {
      head.step(season, heads, random);
    }
  }

  void apply(SakuraMotionSettings settings, double blend) {
    speed += (settings.speed * .01 - speed) * blend;
    // The approved minimum already enlarges the painted petals by 20%.
    scale += (settings.size * .012 - scale) * blend;
    density += (settings.amount * .01 - density) * blend;
  }

  void refreshStill(SakuraMotionSettings settings) {
    apply(settings, 1);
    notifyListeners();
  }

  void advance(double dt, SakuraMotionSettings settings) {
    apply(settings, 1 - exp(-dt * 8));
    _branchStep(dt * .5);
    season += dt * speed;
    _stepHeads();
    for (var i = 0; i < rain.length; i++) {
      final petal = rain[i];
      petal.age += dt * speed;
      if (petal.age >= petal.life) rain[i] = _fresh();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    shader.dispose();
    image.dispose();
    super.dispose();
  }
}
