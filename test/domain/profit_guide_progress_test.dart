import 'dart:convert';

import 'package:bdo_craft_planner_flutter/app/state/planner_application_controller.dart';
import 'package:bdo_craft_planner_flutter/domain/market/profit_guide.dart';
import 'package:bdo_craft_planner_flutter/domain/state/planner_state_json_codec.dart';
import 'package:bdo_craft_planner_flutter/features/market/profit_guide_progress.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/application_test_harness.dart';

void main() {
  test('the original Gather preference still compares both sources', () async {
    final h = await ApplicationTestHarness.create();
    addTearDown(h.dispose);
    final app = h.bundle.controller;
    final progress = ProfitGuideProgress(app);
    addTearDown(progress.dispose);
    app.updateDocument(
      (s) => s.copyWith(
        extensions: {
          ...s.extensions,
          'profitGuide.v1': {
            'selfGather': true,
            'exclusions': ['Wheat'],
          },
        },
      ),
    );
    expect(progress.hasPreference, isTrue);
    expect(progress.source, ProfitGuideSource.any);
    for (final source in [
      ProfitGuideSource.gather,
      ProfitGuideSource.buy,
      ProfitGuideSource.any,
    ]) {
      progress.setSource(source);
      expect(progress.source, source);
      expect(progress.exclusions, {'Wheat'});
    }
  });

  const route = ProfitGuidePlan(
    name: 'Beer',
    sold: 8,
    gross: 24000,
    net: 15600,
    cost: 4000,
    minBid: 3000,
    buys: [ProfitGuideBuy('Potato', 5, 4000, 800, false)],
    gathers: [ProfitGuideGather('Wheat', 5, null)],
    steps: [
      ProfitGuideStep(
        'Beer',
        'Cooking',
        2,
        8,
        4000,
        {'Potato': 5, 'Wheat': 5},
        [
          ProfitGuideBatch(1, {'Potato': 5}),
          ProfitGuideBatch(1, {'Wheat': 5}),
        ],
      ),
    ],
    surplus: {},
  );
  final plan = {
    'route': route.toJson(),
    'region': 'eu',
    'at': '2026-12-29T04:00:00Z',
    'rate': 65000,
    'depth': {
      'Beer': [
        0,
        8,
        [
          [3000, 8],
        ],
      ],
    },
  };
  test('save, restart, and undo a replaced plan and a cleared plan', () async {
    final h = await ApplicationTestHarness.create(
      saveStateFactory: (repository) => repository.save,
    );
    addTearDown(h.dispose);
    final app = h.bundle.controller;
    final before = ProfitGuideProgress(app);
    addTearDown(before.dispose);
    expect(before.hasPreference, isFalse);
    expect(before.plan, isNull);
    expect(before.canUndo, isFalse);
    before
      ..setSource(ProfitGuideSource.buy)
      ..setIgnoredRecipe('Beer', true)
      ..setIgnoredRecipe('Bread', true)
      ..setIgnoredRecipe('Bread', false)
      ..setExclusions(['Wheat', 'Potato', 'Potato', ''])
      ..start(plan, firstStep: 'cook:9213')
      ..setCompleted('buy:7003', true)
      ..setCompleted('buy:7003', false);
    app.updateDocument(
      (s) => s.copyWith(extensions: {...s.extensions, 'other': true}),
    );
    before.start({'name': 'Pickled Vegetables'});
    await before.flush();
    await app.dispose();

    final repository = h.bundle.stateRepository;
    final saved = (await repository.load(h.bundle.catalog)).state;
    // A profile write from a build that has no guide feature must retain
    // unrecognized extensions while saving its own preferences.
    const codec = PlannerStateJsonCodec();
    final returned = codec.decode(
      codec.encode(
        saved.copyWith(applicationVersion: '0.1.25', showDeleteTools: true),
      ),
    );
    expect(returned.extensions, saved.extensions);
    final reopened = PlannerApplicationController(
      initialState: returned,
      catalog: h.bundle.catalog,
      saveState: repository.save,
    );
    addTearDown(reopened.dispose);
    final after = ProfitGuideProgress(reopened);
    addTearDown(after.dispose);
    expect(after.hasPreference, isTrue);
    expect(after.source, ProfitGuideSource.buy);
    expect(after.ignoredRecipes, {'Beer'});
    expect(after.exclusions, {'Wheat', 'Potato'});
    expect(after.plan!['name'], 'Pickled Vegetables');
    expect(after.completed, isEmpty);
    expect(after.canUndo, isTrue);
    after.undo();
    expect(after.plan, plan);
    final reopenedRoute = ProfitGuidePlan.fromJson(after.plan!['route']);
    expect(reopenedRoute.toJson(), route.toJson());
    expect(after.completed, {'cook:9213'});
    after.undo();
    expect(after.completed, {'cook:9213', 'buy:7003'});
    after
      ..setSource(ProfitGuideSource.gather)
      ..reset();
    expect(after.plan, isNull);
    expect(after.completed, isEmpty);
    expect(after.canUndo, isTrue);
    await reopened.dispose();
    final finalController = PlannerApplicationController(
      initialState: (await repository.load(h.bundle.catalog)).state,
      catalog: h.bundle.catalog,
      saveState: repository.save,
    );
    addTearDown(finalController.dispose);
    final restored = ProfitGuideProgress(finalController);
    addTearDown(restored.dispose);
    expect(restored.plan, isNull);
    restored.undo();
    expect(restored.plan, plan);
    expect(restored.completed, {'cook:9213', 'buy:7003'});
    expect(restored.source, ProfitGuideSource.gather);
    expect(restored.ignoredRecipes, {'Beer'});
    expect(restored.exclusions, {'Wheat', 'Potato'});
    restored
      ..undo()
      ..undo();
    expect(restored.completed, isEmpty);
    expect(restored.canUndo, isFalse);
    expect(finalController.documentSnapshot.extensions['other'], true);
    expect(finalController.documentSnapshot.showDeleteTools, isTrue);
  });

  test('checkboxes are idempotent and snapshots cannot drift', () async {
    var writes = 0;
    final h = await ApplicationTestHarness.create(
      saveStateFactory: (_) => (state) async {
        writes++;
        return state;
      },
    );
    addTearDown(h.dispose);
    final app = h.bundle.controller;
    final progress = ProfitGuideProgress(app);
    addTearDown(progress.dispose);
    final input = <String, dynamic>{
      'steps': ['buy'],
    };
    var changes = 0;
    progress
      ..addListener(() => changes++)
      ..setCompleted('buy', true)
      ..reset()
      ..undo()
      ..start(input, firstStep: 'buy')
      ..setCompleted('buy', true);
    await progress.flush();
    expect(writes, 1);
    (input['steps'] as List).clear();
    expect(progress.plan!['steps'], ['buy']);
    expect(() => progress.completed.clear(), throwsUnsupportedError);
    expect(
      () => progress.start({'invalid': double.nan}),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
    app.freezeMutationsForRestart();
    progress
      ..reset()
      ..setSource(ProfitGuideSource.any);
    expect(progress.completed, {'buy'});
    expect(progress.hasPreference, isFalse);
    expect(changes, 1);
    app.resumeMutationsAfterRestartFailure();
    progress.undo();
    expect(progress.canUndo, isFalse);
    expect(progress.completed, isEmpty);
  });

  test(
    'failed writes are reported and retried without losing unrelated edits',
    () async {
      var fail = true;
      final h = await ApplicationTestHarness.create(
        saveStateFactory: (repository) => (state) async {
          if (fail) throw StateError('Full disk');
          return repository.save(state);
        },
      );
      addTearDown(h.dispose);
      final app = h.bundle.controller;
      final progress = ProfitGuideProgress(app);
      addTearDown(progress.dispose);
      progress.start(plan);
      await expectLater(progress.flush(), throwsStateError);
      final repo = h.bundle.stateRepository;
      final lastGood = (await repo.load(h.bundle.catalog)).state;
      expect(lastGood.extensions.containsKey('profitGuide.v1'), isFalse);
      fail = false;
      app.updateDocument((s) => s.copyWith(showDeleteTools: true));
      await progress.flush();
      expect(app.saveError.value, isNull);
      final reloaded = (await repo.load(h.bundle.catalog)).state;
      expect(
        reloaded.extensions['profitGuide.v1'],
        app.documentSnapshot.extensions['profitGuide.v1'],
      );
      expect(reloaded.showDeleteTools, isTrue);
    },
  );
}
