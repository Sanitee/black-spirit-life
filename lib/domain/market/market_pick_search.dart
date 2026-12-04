import 'dart:async';
import 'dart:isolate';

import 'market_cancellation.dart';
import 'market_inventory_picks.dart';

typedef _PlanUpdate = ({bool first, List<InventoryPick> picks});
typedef _SearchRequest = ({
  InventoryPickInputs input,
  SendPort reply,
  bool preview,
});

void _search(_SearchRequest request) {
  final picks = calculateInventoryPicks(
    request.input,
    onFirstPlan: request.preview
        ? (picks) => request.reply.send((first: true, picks: picks))
        : null,
  );
  Isolate.exit(request.reply, (first: false, picks: picks));
}

/// Send the first feasible board while the same worker refines its choices.
/// Cancelling a refresh also stops its CPU work when the inputs change.
Future<List<InventoryPick>> refineInventoryPicks(
  InventoryPickInputs input,
  MarketCancellationToken token, {
  void Function(List<InventoryPick>)? onFirstPlan,
}) async {
  token.throwIfCancelled();
  final events = ReceivePort();
  Isolate? worker;
  StreamSubscription<void>? cancellation;
  try {
    worker = await Isolate.spawn(
      _search,
      (input: input, reply: events.sendPort, preview: onFirstPlan != null),
      onExit: events.sendPort,
      onError: events.sendPort,
      errorsAreFatal: true,
      debugName: 'Market Picks',
    );
    token.throwIfCancelled();
    final active = worker;
    cancellation = token.whenCancelled.asStream().listen((_) {
      active.kill(priority: Isolate.immediate);
    });
    await for (final event in events) {
      token.throwIfCancelled();
      if (event is _PlanUpdate) {
        if (!event.first) return event.picks;
        onFirstPlan?.call(event.picks);
      } else if (event is List && event.length == 2) {
        throw RemoteError(event[0].toString(), event[1].toString());
      } else {
        throw StateError('Market Picks worker exited before returning a plan');
      }
    }
    throw StateError('Market Picks worker ended before returning a plan');
  } finally {
    worker?.kill(priority: Isolate.immediate);
    events.close();
    await cancellation?.cancel();
  }
}
