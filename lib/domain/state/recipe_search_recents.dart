import 'planner_state.dart';
import 'state_copy.dart';

const recipeSearchRecentsKey = 'recipeSearchRecents';

/// Small, per-mode/per-picker history of successful choices, never search text.
List<String> recipeSearchRecents(ModeState state, String scope) {
  final all = state.extensions[recipeSearchRecentsKey];
  final values = all is Map ? all[scope] : null;
  if (values is! List) return const [];
  final seen = <String>{};
  return values
      .whereType<String>()
      .where((name) {
        return name.trim().isNotEmpty && seen.add(name.toLowerCase());
      })
      .take(5)
      .toList(growable: false);
}

ModeState changeRecipeSearchRecent(
  ModeState state,
  String scope,
  String name, {
  bool remove = false,
}) {
  final previous = recipeSearchRecents(state, scope);
  final values = [
    if (!remove && name.trim().isNotEmpty) name,
    ...previous.where((item) => item.toLowerCase() != name.toLowerCase()),
  ].take(5).toList();
  if (previous.length == values.length &&
      List.generate(
        values.length,
        (i) => previous[i] == values[i],
      ).every((v) => v)) {
    return state;
  }
  final old = state.extensions[recipeSearchRecentsKey];
  final histories = <String, Object?>{
    if (old is Map)
      for (final key in old.keys.whereType<String>()) key: old[key],
  };
  if (values.isEmpty) {
    histories.remove(scope);
  } else {
    histories[scope] = values;
  }
  final extensions = Map<String, Object?>.of(state.extensions);
  if (histories.isEmpty) {
    extensions.remove(recipeSearchRecentsKey);
  } else {
    extensions[recipeSearchRecentsKey] = histories;
  }
  return state.copyWith(extensions: extensions);
}
