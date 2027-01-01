import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../app/state/planner_application_controller.dart';
import '../../domain/market/profit_guide.dart' show ProfitGuideSource;
import '../../domain/state/planner_state.dart' show JsonMap;

/// One walkthrough per profile. The planner already loads extensions at startup,
/// holds the shared writer lease, serializes writes and flushes before closing.
/// Reading the current document also follows imports and unrelated profile edits.
final class ProfitGuideProgress extends ChangeNotifier {
  ProfitGuideProgress(this._app);

  static const _key = 'profitGuide.v1';
  final PlannerApplicationController _app;

  JsonMap get _data => _map(_app.documentSnapshot.extensions[_key]) ?? const {};
  JsonMap? get _session => _map(_data['session']);
  JsonMap? get _previous => _map(_data['previous']);

  Map<String, dynamic>? get plan => _map(_session?['plan']);
  bool get hasPreference => _data['selfGather'] is bool;
  // The original opt-in allowed either method. Keep that meaning on upgrade.
  ProfitGuideSource get source {
    final data = _data;
    if (data['selfGather'] == false) return ProfitGuideSource.buy;
    if (data['requireGathering'] == true) return ProfitGuideSource.gather;
    return ProfitGuideSource.any;
  }

  Set<String> get exclusions => Set.unmodifiable(_strings(_data['exclusions']));
  Set<String> get ignoredRecipes =>
      Set.unmodifiable(_strings(_data['ignoredRecipes']));
  Set<String> get completed =>
      Set.unmodifiable(_strings(_session?['completed']));
  bool get canUndo => _history.isNotEmpty || _previous != null;

  // Only edits that changed the checkbox are recorded. Replaying a toggle
  // reverses it in either direction without copying the quote for every tick.
  Iterable<String> get _history => _strings(_session?['toggles']);

  void setSource(ProfitGuideSource value) {
    if (hasPreference && source == value) return;
    _save({
      ..._data,
      'selfGather': value != ProfitGuideSource.buy,
      'requireGathering': value == ProfitGuideSource.gather,
    });
  }

  void setExclusions(Iterable<String> names) {
    final next = _strings(names).toSet();
    if (setEquals(next, exclusions)) return;
    _save({..._data, 'exclusions': next.toList()});
  }

  void setIgnoredRecipe(String name, bool ignored) {
    final next = ignoredRecipes.toSet();
    if (name.isEmpty || !(ignored ? next.add(name) : next.remove(name))) return;
    _save({..._data, 'ignoredRecipes': next.toList()});
  }

  /// Pin the quote and its first completed step in a single profile write.
  void start(Map<String, dynamic> plan, {String? firstStep}) {
    // Validate and detach the caller's payload before it can enter any save.
    final snapshot = jsonDecode(jsonEncode(plan)) as JsonMap;
    final next = {..._data};
    if (_session case final active?) next['previous'] = active;
    next['session'] = {
      'plan': snapshot,
      if (firstStep != null && firstStep.trim().isNotEmpty) ...{
        'completed': [firstStep],
        'toggles': [firstStep],
      },
    };
    _save(next);
  }

  void setCompleted(String key, bool done) {
    final current = _session;
    if (current == null || key.trim().isEmpty) return;
    final checked = completed.toSet();
    if (!(done ? checked.add(key) : checked.remove(key))) return;
    _save({
      ..._data,
      'session': {
        ...current,
        'completed': checked.toList(),
        'toggles': [..._history, key],
      },
    });
  }

  /// Retain the most recently replaced walkthrough and its checkbox history.
  /// Preferences are independent of the walkthrough and survive undo/reset.
  void reset() {
    final current = _session;
    if (current == null) return;
    final next = {..._data, 'previous': current}..remove('session');
    _save(next);
  }

  void undo() {
    final history = _history.toList();
    if (history.isNotEmpty) {
      final key = history.removeLast();
      final checked = completed.toSet();
      if (!checked.remove(key)) checked.add(key);
      _save({
        ..._data,
        'session': {
          ...?_session,
          'completed': checked.toList(),
          'toggles': history,
        },
      });
    } else if (_previous case final previous?) {
      _save({..._data, 'session': previous}..remove('previous'));
    }
  }

  void _save(JsonMap next) {
    var changed = false;
    _app.updateDocument((document) {
      changed = true;
      return document.copyWith(
        extensions: {...document.extensions, _key: next},
      );
    }, immediate: true);
    if (changed) notifyListeners();
  }

  Future<void> flush() async {
    await _app.flush();
    if (_app.saveError.value case final error?) throw StateError(error);
  }

  static JsonMap? _map(Object? value) => value is JsonMap ? value : null;

  static Iterable<String> _strings(Object? value) => value is Iterable
      ? value.whereType<String>().where((s) => s.trim().isNotEmpty)
      : const [];
}
