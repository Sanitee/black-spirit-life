import 'dart:math' as math;

import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../visual/components/studio_finish.dart' show motionAllowed;
import 'recipe_worker_adjustment.dart';
import 'recipe_worker_controller.dart';

/// Keep the original icon button in charge of taps, shortcuts, semantics and
/// disabled feedback. Its wrapper is not a second focus stop.
class WorkerAdjustmentTrigger extends StatefulWidget {
  const WorkerAdjustmentTrigger({
    super.key,
    required this.controller,
    required this.demand,
    required this.resourceId,
    required this.add,
    required this.child,
  });
  final RecipeWorkerController controller;
  final BdoWorkerRecipeDemand demand;
  final String? resourceId;
  final bool add;
  final IconButton child;

  @override
  State<WorkerAdjustmentTrigger> createState() =>
      _WorkerAdjustmentTriggerState();
}

class _WorkerAdjustmentTriggerState extends State<WorkerAdjustmentTrigger> {
  final _owner = Object();

  void _show() {
    if (widget.child.onPressed == null) return;
    widget.controller.previewAdjustment(
      widget.demand,
      add: widget.add,
      resourceId: widget.resourceId,
      owner: _owner,
    );
  }

  @override
  void dispose() {
    // MouseRegion.onExit doesn't fire when a row is collapsed or scrolled out.
    _dismiss(widget.controller, _owner);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    skipTraversal: true,
    canRequestFocus: false,
    includeSemantics: false,
    onFocusChange: (focused) {
      if (!focused) {
        widget.controller.clearAdjustment(_owner);
      } else if (FocusManager.instance.highlightMode ==
          FocusHighlightMode.traditional) {
        _show();
      }
    },
    child: MouseRegion(
      opaque: false,
      onEnter: (event) {
        if (event.buttons == 0) _show();
      },
      onExit: (_) => widget.controller.clearAdjustment(_owner),
      child: widget.child,
    ),
  );
}

void _dismiss(RecipeWorkerController controller, Object owner) {
  if (!identical(controller.adjustment.value?.owner, owner)) return;
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => controller.clearAdjustment(owner),
    );
  } else {
    controller.clearAdjustment(owner);
  }
}

/// Reads the same camera as the markers. Never initiates pan, zoom or a solve.
class RecipeWorkerPreview extends StatelessWidget {
  const RecipeWorkerPreview({
    super.key,
    required this.controller,
    required this.camera,
    required this.viewport,
    required this.safe,
    required this.artwork,
  });
  final RecipeWorkerController controller;
  final BdoMapCameraController camera;
  final Size viewport;
  final Rect safe;
  final Widget Function(String, double) artwork;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.adjustment,
    builder: (context, change, _) {
      if (change == null) return const SizedBox.shrink();
      if (!TickerMode.valuesOf(context).enabled) {
        _dismiss(controller, change.owner);
        return const SizedBox.shrink();
      }
      return _ActivePreview(key: ObjectKey(change), map: this, change: change);
    },
  );
}

class _ActivePreview extends StatefulWidget {
  const _ActivePreview({super.key, required this.map, required this.change});
  final RecipeWorkerPreview map;
  final RecipeWorkerAdjustment change;
  @override
  State<_ActivePreview> createState() => _ActivePreviewState();
}

class _ActivePreviewState extends State<_ActivePreview>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _travel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );

  @override
  void initState() {
    super.initState();
    widget.map.camera.addListener(_clear);
    FocusManager.instance.addEarlyKeyEventHandler(_escape);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!motionAllowed(context)) {
      _travel.value = 1;
    } else if (!_travel.isAnimating && !_travel.isCompleted) {
      _travel.forward();
    }
  }

  @override
  void didUpdateWidget(_ActivePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.map.camera != widget.map.camera) {
      oldWidget.map.camera.removeListener(_clear);
      widget.map.camera.addListener(_clear);
      _clear();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _clear();
  }

  KeyEventResult _escape(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        identical(widget.map.controller.adjustment.value, widget.change)) {
      _clear();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _clear() => _dismiss(widget.map.controller, widget.change.owner);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.map.camera.removeListener(_clear);
    FocusManager.instance.removeEarlyKeyEventHandler(_escape);
    _travel.dispose();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.map, change = widget.change;
    final p = context.mapChrome;
    final color = change.add ? p.warning : p.error;
    Offset project(BdoWorkerNode node) =>
        map.camera.worldToScreen(node.location.mapPoint, map.viewport);
    final target = project(change.site);
    final safe = map.safe;
    final onMap = safe.contains(target);
    final message =
        '${change.add ? 'Add' : 'Remove'} ${change.material}, ${change.place}. '
        'Nodes ${RecipeWorkerAdjustment.signed(change.nodeDelta)} CP, '
        'Lodging ${RecipeWorkerAdjustment.signed(change.lodgingDelta)} CP. '
        '${change.remaining} CP left.';
    return Semantics(
      liveRegion: true,
      label: message,
      excludeSemantics: true,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('worker-preview-roads'),
                painter: _RoadSweep(
                  travel: _travel,
                  roads: [
                    for (final (a, b) in change.edges) (project(a), project(b)),
                  ],
                  target: target,
                  color: color,
                ),
              ),
            ),
          ),
          if (onMap)
            Positioned(
              left: target.dx - 15,
              top: target.dy - 15,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.canvas,
                  shape: BoxShape.circle,
                ),
                child: BdoNodeTypeImage(
                  sourceIconType:
                      change.site.supportedSourceIconType ??
                      bdoWorkerActivitySourceIconType(change.site.activity),
                  size: 30,
                ),
              ),
            ),
          if (safe.width > 84 && safe.height > 46)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: _PreviewLocation(target, safe),
                child: _bubble(context, color, onMap),
              ),
            ),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context, Color color, bool onMap) {
    final map = widget.map, change = widget.change;
    final p = context.mapChrome;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final compact = map.safe.width < 202 * scale;
    final cost = '${RecipeWorkerAdjustment.signed(change.total)} CP';
    final label = TextStyle(
      color: p.text,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );
    final small = label.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: p.muted,
    );
    final price = Text(cost, style: label.copyWith(color: color), maxLines: 1);
    return DecoratedBox(
      key: const ValueKey('worker-adjustment-preview'),
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ResourceMapGlassPane(
        child: ColoredBox(
          color: p.canvas.withValues(alpha: .80),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: math.min(
                  272 * scale,
                  math.max(134 * scale, map.safe.width - 24),
                ),
                child: Row(
                  children: [
                    if (!compact) ...[
                      map.artwork(change.material, 36),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            change.material,
                            style: label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            change.place,
                            style: small,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (compact) price,
                        ],
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Preview', style: small),
                          price,
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Place the callout on the map side of the panel and keep the destination
/// visible even close to the map edges.
class _PreviewLocation extends SingleChildLayoutDelegate {
  const _PreviewLocation(this.point, this.safe);
  final Offset point;
  final Rect safe;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(safe.size);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (point.dx - childSize.width / 2).clamp(
      safe.left,
      math.max(safe.left, safe.right - childSize.width),
    ).toDouble();
    final y = (point.dy - childSize.height / 2).clamp(
      safe.top,
      math.max(safe.top, safe.bottom - childSize.height),
    ).toDouble();
    const gap = 38.0;
    if (point.dy - gap - childSize.height >= safe.top &&
        point.dy <= safe.bottom) {
      return Offset(x, point.dy - gap - childSize.height);
    }
    if (point.dy + gap + childSize.height <= safe.bottom &&
        point.dy >= safe.top) {
      return Offset(x, point.dy + gap);
    }
    if (point.dx + gap + childSize.width <= safe.right &&
        point.dx >= safe.left) {
      return Offset(point.dx + gap, y);
    }
    if (point.dx - gap - childSize.width >= safe.left &&
        point.dx <= safe.right) {
      return Offset(point.dx - gap - childSize.width, y);
    }
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_PreviewLocation oldDelegate) =>
      safe != oldDelegate.safe || point != oldDelegate.point;
}

class _RoadSweep extends CustomPainter {
  _RoadSweep({
    required this.travel,
    required this.roads,
    required this.target,
    required this.color,
  }) : super(repaint: travel);

  final Animation<double> travel;
  final List<(Offset, Offset)> roads;
  final Offset target;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = Curves.easeOutCubic.transform(travel.value);
    final track = Paint()
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xb5101a22);
    final line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = color;
    final bounds = (Offset.zero & size).inflate(8);
    var remaining =
        progress *
        roads.fold<double>(0, (n, edge) => n + (edge.$2 - edge.$1).distance);
    for (final (a, b) in roads) {
      if (remaining <= 0) break;
      final length = (b - a).distance;
      if (length == 0) continue;
      final shown = math.min(length, remaining);
      remaining -= length;
      final direction = (b - a) / length;
      final end = a + direction * shown;
      if (!Rect.fromPoints(a, end).inflate(1).overlaps(bounds)) continue;
      canvas.drawLine(a, end, track);
      // A large overzoom can put one or both endpoints many screens away.
      final start = math.max(
        0.0,
        ((a - bounds.center).distance - bounds.longestSide) ~/ 14 * 14.0,
      );
      final limit = math.min(shown, start + bounds.longestSide * 2 + 14);
      for (double d = start; d < limit; d += 14) {
        canvas.drawLine(
          a + direction * d,
          a + direction * math.min(d + 7, limit),
          line,
        );
      }
    }
    final circle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = track.color;
    canvas.drawCircle(target, 20, circle);
    circle
      ..strokeWidth = 2
      ..color = color;
    canvas.drawCircle(target, 20, circle);
    if (progress < 1) {
      circle.color = color.withValues(alpha: 1 - progress);
      canvas.drawCircle(target, 20 + progress * 16, circle);
    }
  }

  @override
  bool shouldRepaint(_RoadSweep oldDelegate) =>
      oldDelegate.target != target ||
      oldDelegate.color != color ||
      oldDelegate.roads != roads;
}
