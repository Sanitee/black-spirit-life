/// Shared across the three craft modes. Older profiles without a motion choice start animated.
final class SakuraMotionSettings {
  const SakuraMotionSettings({
    this.animated = false,
    this.paused = false,
    this.speed = 20,
    this.size = 130,
    this.amount = 100,
  });

  final bool animated;
  final bool paused;

  /// Hundredths of normal speed.
  final int speed;
  final int size;
  final int amount;

  static const minSpeed = 20, maxSpeed = 75;
  static const minSize = 100, maxSize = 210;

  SakuraMotionSettings copyWith({
    bool? animated,
    bool? paused,
    int? speed,
    int? size,
    int? amount,
  }) => SakuraMotionSettings(
    animated: animated ?? this.animated,
    paused: paused ?? this.paused,
    speed: (speed ?? this.speed).clamp(minSpeed, maxSpeed),
    size: (size ?? this.size).clamp(minSize, maxSize),
    amount: (amount ?? this.amount).clamp(0, 100),
  );

  static SakuraMotionSettings read(Object? data) {
    const defaults = SakuraMotionSettings();
    if (data is! Map) return defaults;
    int? number(String key) {
      final value = data[key];
      return value is num && value.isFinite ? value.round() : null;
    }

    return defaults.copyWith(
      animated: data['animated'] == true,
      paused: data['paused'] == true,
      speed: number('speed'),
      size: number('size'),
      amount: number('amount'),
    );
  }

  Map<String, Object> toJson() => {
    'animated': animated,
    'paused': paused,
    'speed': speed,
    'size': size,
    'amount': amount,
  };
}
