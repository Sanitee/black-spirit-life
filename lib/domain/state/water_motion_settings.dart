/// Preferences are independent for each water theme and shared by craft modes.
final class WaterMotionSettings {
  const WaterMotionSettings() : _themes = const {};
  const WaterMotionSettings._(this._themes);
  static const themeIds = {'stillwater', 'blue-below', 'koi-rain'};
  final Map<String, WaterMotion> _themes;

  WaterMotion forTheme(String id) => _themes[id] ?? WaterMotion.defaultsFor(id);

  WaterMotionSettings withTheme(String id, WaterMotion value) =>
      WaterMotionSettings._({..._themes, id: value});

  static WaterMotionSettings read(Object? data) {
    if (data is! Map) return const WaterMotionSettings();
    return WaterMotionSettings._({
      for (final entry in data.entries)
        if (entry.key is String && entry.value is Map)
          entry.key as String: WaterMotion._read(
            entry.key as String,
            entry.value as Map,
          ),
    });
  }

  Map<String, Object> toJson() =>
      _themes.map((id, motion) => MapEntry(id, motion.toJson()));
}

final class WaterMotion {
  const WaterMotion({
    this.animated = false,
    this.paused = false,
    this.speed = 50,
    this.strength = 60,
    this.loader = 'theme',
  });

  final bool animated;
  final bool paused;
  final int speed;
  final int strength;
  final String loader;
  static const minPercent = 25, maxPercent = 125;

  static WaterMotion defaultsFor(String id) => switch (id) {
    'stillwater' => const WaterMotion(speed: 60),
    'koi-rain' => const WaterMotion(strength: 40),
    _ => const WaterMotion(),
  };

  WaterMotion copyWith({
    bool? animated,
    bool? paused,
    int? speed,
    int? strength,
    String? loader,
  }) => WaterMotion(
    animated: animated ?? this.animated,
    loader: loader ?? this.loader,
    paused: paused ?? this.paused,
    speed: (speed ?? this.speed).clamp(minPercent, maxPercent),
    strength: (strength ?? this.strength).clamp(minPercent, maxPercent),
  );

  static WaterMotion _read(String id, Map data) {
    int? number(String key) {
      final value = data[key];
      return value is num && value.isFinite ? value.round() : null;
    }

    // The first Beta saved 100/100 even when only the loader changed.
    // Migrate that pair once, allowing users to deliberately set it again.
    final oldDefaults =
        data['motionVersion'] == null &&
        data['speed'] == 100 &&
        data['strength'] == 100;
    return defaultsFor(id).copyWith(
      animated: data['animated'] == true,
      loader: switch (data['loader']) {
        'smoke' => 'smoke',
        'blossom' => 'blossom',
        _ => 'theme',
      },
      paused: data['paused'] == true,
      speed: oldDefaults ? null : number('speed'),
      strength: oldDefaults ? null : number('strength'),
    );
  }

  Map<String, Object> toJson() => {
    'motionVersion': 2,
    'animated': animated,
    'paused': paused,
    'speed': speed,
    'strength': strength,
    if (loader != 'theme') 'loader': loader,
  };
}
