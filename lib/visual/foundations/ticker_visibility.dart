import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// For transient feedback whose resting layout is identical on and off stage.
/// Listen for the stop signal without rebuilding an entire retained subtree
/// every time a parent tab is hidden or shown.
mixin TickerVisibility<T extends StatefulWidget> on State<T> {
  ValueListenable<TickerModeData>? _mode;

  bool get tickersEnabled => _mode!.value.enabled;

  @protected
  void onTickersDisabled();

  void _changed() {
    if (!tickersEnabled) onTickersDisabled();
  }

  void _listen() {
    final mode = TickerMode.getValuesNotifier(context);
    if (identical(mode, _mode)) return;
    _mode?.removeListener(_changed);
    _mode = mode..addListener(_changed);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void activate() {
    super.activate();
    _listen();
    _changed();
  }

  @override
  void dispose() {
    _mode?.removeListener(_changed);
    super.dispose();
  }
}
