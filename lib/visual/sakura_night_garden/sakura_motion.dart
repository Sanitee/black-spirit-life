import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../domain/state/sakura_motion_settings.dart';

part 'sakura_garden.dart';
part 'sakura_paint.dart';

/// One clock for the visible planner. Only the decorative layers repaint.
class SakuraMotionHost extends StatefulWidget {
  const SakuraMotionHost({
    super.key,
    required this.active,
    required this.settings,
    required this.child,
  });
  final bool active;
  final ValueListenable<SakuraMotionSettings> settings;
  final Widget child;
  @override
  State<SakuraMotionHost> createState() => _SakuraMotionHostState();
}

class _SakuraMotionHostState extends State<SakuraMotionHost>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _lifecycle;
  _Garden? _garden;
  Duration? _last;
  bool _loading = false, _visible = false, _enabled = false;
  bool _hidden =
      SchedulerBinding.instance.lifecycleState == AppLifecycleState.hidden;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_changed);
    _lifecycle = AppLifecycleListener(
      onHide: () => _hide(true),
      onShow: () => _hide(false),
    );
  }

  void _hide(bool hidden) {
    _hidden = hidden;
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(SakuraMotionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings != oldWidget.settings) {
      oldWidget.settings.removeListener(_changed);
      widget.settings.addListener(_changed);
    }
    _sync();
  }

  void _changed() {
    final before = _enabled;
    _sync();
    if (_enabled && widget.settings.value.paused) {
      _garden?.refreshStill(widget.settings.value);
    }
    if (before != _enabled) setState(() {});
  }

  Future<void> _load() async {
    _loading = true;
    try {
      final garden = await _Garden.load(widget.settings);
      if (!mounted) {
        garden.dispose();
        return;
      }
      setState(() => _garden = garden);
      _sync();
    } catch (error) {
      // Keep the original still illustration if the optional art cannot load.
      debugPrint('Sakura motion unavailable: $error');
    } finally {
      _loading = false;
    }
  }

  void _sync() {
    final settings = widget.settings.value;
    _enabled = widget.active && _visible && settings.animated;
    if (_enabled && !_hidden && _garden == null && !_loading) _load();
    final running = _enabled && !_hidden && !settings.paused && _garden != null;
    if (running && !_ticker.isActive) {
      _last = null;
      _ticker.start();
    } else if (!running && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - (_last ?? elapsed)).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt > 0) _garden!.advance(min(dt, .06), widget.settings.value);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_changed);
    _lifecycle.dispose();
    _ticker.dispose();
    _garden?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _MotionScope(garden: _enabled ? _garden : null, child: widget.child);
}

class _MotionScope extends InheritedWidget {
  const _MotionScope({required this.garden, required super.child});
  final _Garden? garden;
  @override
  bool updateShouldNotify(_MotionScope oldWidget) => oldWidget.garden != garden;
}

enum SakuraLayer { branch, petals, queue, need }

class SakuraDecoration extends StatelessWidget {
  const SakuraDecoration(
    this.layer, {
    super.key,
    this.child = const SizedBox.expand(),
  });
  final SakuraLayer layer;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final garden = context
        .dependOnInheritedWidgetOfExactType<_MotionScope>()
        ?.garden;
    if (garden == null ||
        !TickerMode.valuesOf(context).enabled ||
        MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final painting = IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey('sakura-motion-${layer.name}'),
          painter: _SakuraPainter(garden, layer),
          isComplex: true,
          willChange: true,
          child: const SizedBox.expand(),
        ),
      ),
    );
    if (layer == SakuraLayer.queue || layer == SakuraLayer.need) {
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          Positioned(top: -37, bottom: -8, left: 0, right: 0, child: painting),
        ],
      );
    }
    return painting;
  }
}
