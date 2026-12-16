import 'dart:io';

import '../../domain/state/planner_state.dart';

/// A tiny, disposable hint lets the first frame follow the last saved theme
/// without opening or decoding the user's planner document a second time.
class StartupArtwork {
  StartupArtwork(Directory runtime)
    : _hint = File('${runtime.path}/loading-scene.txt');

  final File _hint;
  String? _last;

  Future<String?> read() async {
    try {
      if (await _hint.length() > 80) return null;
      return await _hint.readAsString();
    } on IOException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> remember(PlannerState saved) async {
    final id = saved.forMode(saved.activeMode).appearance.background;
    final value = '$id/${saved.waterMotion.forTheme(id).loader}';
    if (_last == value) return;
    try {
      await _hint.parent.create(recursive: true);
      await _hint.writeAsString(value);
      _last = value;
    } on IOException {
      // A missing hint can only affect the next splash screen.
    }
  }
}
