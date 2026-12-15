import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/models/craft_mode.dart';
import '../../domain/planner/utensil_time.dart';
import '../../visual/visual.dart';
import '../shared/profile_game_icon.dart';

class AfkBatchTime extends StatelessWidget {
  const AfkBatchTime({
    required this.skill,
    required this.crafts,
    required this.cookingMastery,
    required this.seconds,
    super.key,
  });

  final CraftMode skill;
  final int crafts;
  final int cookingMastery;
  final double seconds;

  @override
  Widget build(BuildContext context) {
    final estimate = estimateUtensilTime(
      crafts: crafts,
      secondsPerAction: seconds,
      cookingMastery: skill == CraftMode.cooking ? cookingMastery : null,
    );
    if (estimate == null) return const SizedBox.shrink();
    return _Countdown(key: ValueKey((estimate, seconds)), estimate: estimate);
  }
}

/// Lives with the displayed batch. A tick only refreshes this label and
/// never marks a craft complete or changes inventory.
class _Countdown extends StatefulWidget {
  const _Countdown({required this.estimate, super.key});
  final Duration estimate;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;
  late int _remaining = widget.estimate.inSeconds;
  bool _started = false;

  void _pause() {
    _timer?.cancel();
    _timer = null;
  }

  void _toggle() {
    if (_timer != null) {
      setState(_pause);
      return;
    }
    final start = _remaining;
    setState(() {
      _started = true;
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() {
          // Count missed ticks when Windows was busy.
          _remaining = (start - timer.tick).clamp(0, start);
          if (_remaining == 0) _pause();
        });
      });
    });
  }

  void _reset() {
    setState(() {
      _pause();
      _started = false;
      _remaining = widget.estimate.inSeconds;
    });
  }

  @override
  void dispose() {
    _pause();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.visualTheme;
    final time = Duration(seconds: _remaining);
    final duration = [
      if (time.inHours > 0) '${time.inHours}h',
      if (time.inMinutes > 0) '${time.inMinutes % 60}m',
      if (time.inHours == 0 || _started) '${time.inSeconds % 60}s',
    ].join(' ');
    final toggleLabel = _timer != null
        ? 'Pause timer'
        : _started
        ? 'Resume timer'
        : 'Start timer';
    final accent = theme.palette.primaryBright;
    final radius = BorderRadius.circular(6);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            button: true,
            label: _remaining == 0 ? 'Timer finished' : toggleLabel,
            child: InkWell(
              key: const ValueKey('afk-batch-timer'),
              onTap: _remaining == 0 ? null : _toggle,
              borderRadius: radius,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 30),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_started || _remaining == 0)
                      ProfileIcon(
                        artwork: ProfileArtwork.hourglass,
                        size: MediaQuery.textScalerOf(context).scale(20),
                      )
                    else
                      Icon(
                        _timer == null
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        color: accent,
                        size: MediaQuery.textScalerOf(context).scale(20),
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        duration,
                        key: const ValueKey('afk-batch-duration'),
                        semanticsLabel: _started
                            ? '$duration remaining'
                            : 'Estimated time $duration',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_started)
          Semantics(
            button: true,
            label: 'Reset timer',
            child: InkWell(
              borderRadius: radius,
              onTap: _reset,
              child: SizedBox.square(
                dimension: 30,
                child: Icon(Icons.replay_rounded, size: 20, color: accent),
              ),
            ),
          ),
      ],
    );
  }
}
