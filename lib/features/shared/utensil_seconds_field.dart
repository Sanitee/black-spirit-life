import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/formatting/planner_formatters.dart';
import '../../domain/models/craft_mode.dart';
import '../../visual/visual.dart';
import 'profile_game_icon.dart';

/// Seconds shown at the utensil, including the player's equipment and buffs.
class UtensilSecondsField extends StatefulWidget {
  const UtensilSecondsField({
    required this.skill,
    required this.seconds,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final CraftMode skill;
  final bool enabled;
  final double seconds;
  final ValueChanged<double> onChanged;

  @override
  State<UtensilSecondsField> createState() => _UtensilSecondsFieldState();
}

class _UtensilSecondsFieldState extends State<UtensilSecondsField> {
  String get _formatted => widget.seconds == 0
      ? ''
      : formatEditableQuantity(widget.seconds).replaceAll('.', ',');
  late final _controller = TextEditingController(text: _formatted);
  late final _focus = FocusNode()..addListener(_normalize);

  void _normalize() {
    if (!_focus.hasFocus && _controller.text != _formatted) {
      _controller.text = _formatted;
    }
  }

  @override
  void didUpdateWidget(UtensilSecondsField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds) _normalize();
  }

  @override
  void dispose() {
    _focus.removeListener(_normalize);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.visualTheme;
    final palette = theme.palette;
    final scale = MediaQuery.textScalerOf(context);
    final label = theme.typography.body.copyWith(
      fontSize: 13,
      color: palette.textMuted,
    );
    final accent = palette.primaryBright;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ProfileIcon(artwork: ProfileArtwork.hourglass, size: 19),
        const SizedBox(width: 6),
        Text('Time', style: label),
        const SizedBox(width: 7),
        Flexible(
          child: SizedBox(
            width: scale.scale(82),
            child: Semantics(
              label: '${widget.skill.label} seconds per utensil action',
              child: TextField(
                enabled: widget.enabled,
                key: ValueKey('utensil-seconds:${widget.skill.key}'),
                controller: _controller,
                focusNode: _focus,
                onTapOutside: (_) => _focus.unfocus(),
                cursorColor: accent,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.right,
                style: theme.typography.body.copyWith(
                  color: palette.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
                inputFormatters: [
                  TextInputFormatter.withFunction(
                    (old, next) =>
                        RegExp(r'^\d{0,3}([.,]\d{0,2})?$').hasMatch(next.text)
                        ? next
                        : old,
                  ),
                ],
                onChanged: (text) => widget.onChanged(
                  double.tryParse(text.replaceAll(',', '.')) ?? 0,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 5,
                    horizontal: 3,
                  ),
                  hintText: '—',
                  hintStyle: label,
                  suffixIconConstraints: const BoxConstraints(),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(left: 5, right: 3),
                    child: Text('s', style: label),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: palette.trim),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: accent),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
