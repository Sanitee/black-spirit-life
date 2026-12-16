import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../visual/visual.dart';
import '../../visual/water/water_scenery.dart';
import 'beta_update.dart';

/// The updater shares the sidebar ornament's space with the idle theme artwork.
class BetaUpdateIndicator extends StatefulWidget {
  const BetaUpdateIndicator({
    required this.controller,
    required this.onUpdateNow,
    this.idle = const SizedBox.shrink(),
    super.key,
  });

  static const buttonKey = ValueKey('sidebar-update-action');
  static const iconKey = ValueKey('sidebar-update-spirit');
  static const progressKey = ValueKey('sidebar-update-progress');
  static const loop = 'assets/scenes/sidebar-smoke.webp';
  static const still = 'assets/scenes/sidebar-smoke-rest.webp';

  final BetaUpdateController controller;
  final Future<void> Function() onUpdateNow;
  final Widget idle;

  @override
  State<BetaUpdateIndicator> createState() => _BetaUpdateIndicatorState();
}

class _BetaUpdateIndicatorState extends State<BetaUpdateIndicator> {
  bool activating = false;

  Future<void> _activateUpdate() async {
    if (activating || widget.controller.operationPending) return;
    setState(() => activating = true);
    try {
      await widget.onUpdateNow();
    } finally {
      if (mounted) setState(() => activating = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    child: widget.idle,
    builder: (context, idle) {
      final state = widget.controller.snapshot;
      if (!state.showsIndicator) return idle!;
      final actionable =
          state.phase == BetaUpdatePhase.available ||
          state.phase == BetaUpdatePhase.ready;
      final enabled =
          actionable && !activating && !widget.controller.operationPending;
      final title = switch (state.phase) {
        BetaUpdatePhase.available => 'Update available',
        BetaUpdatePhase.ready => 'Ready to restart',
        BetaUpdatePhase.applying => 'Restarting',
        _ when state.preparing => 'Preparing update',
        _ when state.usesDelta => 'Downloading patch',
        _ => 'Downloading update',
      };
      final action = state.phase == BetaUpdatePhase.ready
          ? 'Restart to update'
          : 'Update now';
      final total = state.sizeBytes;
      final received = state.downloadedBytes;
      final isTransfer =
          state.phase == BetaUpdatePhase.downloading && !state.preparing;
      final detail = actionable
          ? '$action  ↗'
          : state.preparing
          ? (state.usesDelta ? 'Patch downloaded' : 'Download complete')
          : isTransfer && total > 0 && received != null
          ? _transferLabel(received, total)
          : isTransfer && total > 0
          ? '${_sizeLabel(total)} total'
          : '';
      final spec = context.visualTheme;
      final reduced =
          MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled;
      const loop = BetaUpdateIndicator.loop;
      const rest = BetaUpdateIndicator.still;
      final accent = spec.family == RetainedVisualFamily.sakuraNightGarden
          ? const Color(0xffddb08a)
          : spec.palette.primaryBright;
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
      return LayoutBuilder(
        builder: (context, bounds) {
          final compact = bounds.maxHeight < 102 * textScale;
          final status = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                compact && actionable ? action : title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: spec.typography.section.copyWith(
                  color: spec.palette.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (isTransfer) ...[
                SizedBox(height: compact ? 2 : 8),
                SizedBox(
                  width: 162,
                  child: LinearProgressIndicator(
                    key: BetaUpdateIndicator.progressKey,
                    minHeight: 2,
                    color: accent,
                    backgroundColor: spec.palette.text.withAlpha(35),
                    value: total > 0 && received != null
                        ? (received / total).clamp(0, 1)
                        : reduced
                        ? 0
                        : null,
                  ),
                ),
              ] else if (!compact) ...[
                const SizedBox(height: 4),
                SizedBox(
                  height: 14,
                  child: Center(
                    child: state.preparing
                        ? _PreparationDots(color: accent, animate: !reduced)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final side in [0, 1, 2])
                                if (side == 1)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    child: Transform.rotate(
                                      angle: math.pi / 4,
                                      child: ColoredBox(
                                        color: accent,
                                        child: const SizedBox.square(
                                          dimension: 3,
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  SizedBox(
                                    width: 29,
                                    height: 1,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: side == 0
                                              ? [
                                                  accent.withAlpha(0),
                                                  accent.withAlpha(90),
                                                ]
                                              : [
                                                  accent.withAlpha(90),
                                                  accent.withAlpha(0),
                                                ],
                                        ),
                                      ),
                                    ),
                                  ),
                            ],
                          ),
                  ),
                ),
              ],
              if (detail.isNotEmpty && (!compact || isTransfer)) ...[
                SizedBox(height: compact ? 1 : 4),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: spec.typography.meta.copyWith(
                    color: spec.palette.text,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          );
          final label = Semantics(
            button: actionable,
            enabled: actionable ? enabled : null,
            label: [
              title,
              if (state.targetVersion.isNotEmpty && !state.testOnly)
                'Version ${state.targetVersion}',
              if (state.testOnly) 'Local preview',
              if (state.phase == BetaUpdatePhase.available && !state.testOnly)
                'Saves your work and restarts automatically',
              if (detail.isNotEmpty) detail.replaceAll('  ↗', ''),
            ].join('. '),
            onTap: enabled ? _activateUpdate : null,
            child: ExcludeSemantics(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: BetaUpdateIndicator.buttonKey,
                  onTap: enabled ? _activateUpdate : null,
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(
                    width: double.infinity,
                    child: Center(
                      child: FittedBox(fit: BoxFit.scaleDown, child: status),
                    ),
                  ),
                ),
              ),
            ),
          );
          Widget bay(Widget child) {
            if (!spec.isWater) return child;
            final shade = spec.palette.canvasDeep;
            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -11,
                  right: -11,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, .15, .66, .91, 1],
                        colors: [
                          shade.withAlpha(0),
                          shade.withAlpha(238),
                          shade.withAlpha(250),
                          shade.withAlpha(235),
                          shade.withAlpha(0),
                        ],
                      ),
                    ),
                  ),
                ),
                child,
              ],
            );
          }

          if (compact) return bay(label);
          return bay(
            Column(
              children: [
                Expanded(
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, room) {
                        final size = math.min(
                          room.maxHeight,
                          spec.isWater
                              ? room.maxWidth * 1.18
                              : math.min(266.0, room.maxWidth * 266 / 202),
                        );
                        return OverflowBox(
                          maxWidth: size,
                          minWidth: size,
                          minHeight: size,
                          maxHeight: size,
                          child: IgnorePointer(
                            child: RepaintBoundary(
                              child: spec.isWater
                                  ? WaterEmblem(
                                      key: BetaUpdateIndicator.iconKey,
                                      spec: spec,
                                      still: reduced,
                                    )
                                  : Image.asset(
                                      reduced ? rest : loop,
                                      key: BetaUpdateIndicator.iconKey,
                                      excludeFromSemantics: true,
                                      gaplessPlayback: true,
                                      frameBuilder:
                                          (context, image, frame, sync) =>
                                              frame != null || sync || reduced
                                              ? image
                                              : Image.asset(
                                                  rest,
                                                  excludeFromSemantics: true,
                                                ),
                                    ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                SizedBox(
                  height: math.min(96 * textScale, bounds.maxHeight * .48),
                  child: label,
                ),
                SizedBox(height: math.min(12.0, bounds.maxHeight * .03)),
              ],
            ),
          );
        },
      );
    },
  );
}

String _sizeLabel(int bytes) => bytes >= 1000000
    ? '${(bytes / 1000000).toStringAsFixed(1)} MB'
    : bytes >= 1000
    ? '${(bytes / 1000).toStringAsFixed(1)} kB'
    : '$bytes B';

String _transferLabel(int bytes, int total) {
  final divisor = total >= 1000000
      ? 1000000
      : total >= 1000
      ? 1000
      : 1;
  final count = bytes.clamp(0, total);
  return '${(count / divisor).toStringAsFixed(divisor == 1 ? 0 : 1)} / ${_sizeLabel(total)}';
}

class _PreparationDots extends StatefulWidget {
  const _PreparationDots({required this.color, required this.animate});
  final Color color;
  final bool animate;

  @override
  State<_PreparationDots> createState() => _PreparationDotsState();
}

class _PreparationDotsState extends State<_PreparationDots>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  @override
  void initState() {
    super.initState();
    if (widget.animate) pulse.repeat();
  }

  @override
  void didUpdateWidget(_PreparationDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate == widget.animate) return;
    if (widget.animate) {
      pulse.repeat();
    } else {
      pulse.reset();
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: pulse,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        3,
        (i) => Container(
          width: 3,
          height: 3,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(
              alpha: widget.animate
                  ? .68 + .3 * math.cos(2 * math.pi * pulse.value - i * .94)
                  : .8,
            ),
          ),
        ),
      ),
    ),
  );
}
