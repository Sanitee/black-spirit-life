import '../planner/planner_models.dart' as planning;
import 'craft_completion.dart';
import 'planner_state.dart';
import 'state_copy.dart';

const reopenedCraftsKey = 'reopenedCrafts';

/// Explicit extra work for this target/amount, never a change to owned stock.
Map<String, planning.ReopenedCraft> reopenedCrafts(
  ModeState state, {
  String? target,
  int? want,
}) {
  final raw = state.extensions[reopenedCraftsKey];
  if (raw is! Map ||
      raw['target'] != (target ?? state.target) ||
      raw['want'] != (want ?? state.want) ||
      raw['items'] is! Map) {
    return const {};
  }
  final result = <String, planning.ReopenedCraft>{};
  for (final entry in (raw['items'] as Map).entries) {
    final name = entry.key;
    final value = entry.value;
    if (name is! String || name.trim().isEmpty || value is! Map) continue;
    final demand = value['demand'];
    final credits = value['priorCredits'];
    if (demand is! num ||
        !demand.isFinite ||
        demand <= 0 ||
        credits is! num ||
        !credits.isFinite ||
        credits < 0) {
      continue;
    }
    result[name] = (
      demand: demand.toDouble(),
      priorCredits: credits.toDouble(),
    );
  }
  return Map.unmodifiable(result);
}

ModeState reopenCraft(ModeState state, planning.PlanStep step) {
  final items = Map<String, planning.ReopenedCraft>.of(reopenedCrafts(state));
  final folded = step.name.trim().toLowerCase();
  items.removeWhere((name, _) => name.trim().toLowerCase() == folded);
  final credits = craftCredits(state);
  final prior =
      credits.entries
          .where((entry) => entry.key.trim().toLowerCase() == folded)
          .map((entry) => entry.value)
          .firstOrNull ??
      0;
  items[step.name] = (demand: step.demand, priorCredits: prior);
  return state.copyWith(
    completedSteps: state.completedSteps.where(
      (name) => name.trim().toLowerCase() != folded,
    ),
    afkCraftProgress: Map.of(state.afkCraftProgress)
      ..removeWhere(
        (_, progress) =>
            progress.recipeName.trim().toLowerCase() == folded &&
            progress.targetName == state.target &&
            progress.targetAmount == state.want,
      ),
    extensions: {
      ...state.extensions,
      reopenedCraftsKey: {
        'target': state.target,
        'want': state.want,
        'items': {
          for (final entry in items.entries)
            entry.key: {
              'demand': entry.value.demand,
              'priorCredits': entry.value.priorCredits,
            },
        },
      },
    },
  );
}

ModeState clearReopenedCrafts(ModeState state) =>
    state.extensions.containsKey(reopenedCraftsKey)
    ? state.copyWith(
        extensions: Map.of(state.extensions)..remove(reopenedCraftsKey),
      )
    : state;
