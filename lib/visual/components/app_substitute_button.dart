import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import 'app_tooltip.dart';
import 'app_vector_glyph.dart';

/// A compact, visible substitute action shared by item and recipe rows.
class AppSubstituteButton extends StatelessWidget {
  const AppSubstituteButton({
    required this.semanticLabel,
    required this.onPressed,
    this.selected = false,
    this.focusNode,
    super.key,
  });

  static const targetWidth = 30.0;
  static const targetHeight = 28.0;

  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool selected;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final palette = context.visualTheme.palette;
    return MergeSemantics(
      child: Semantics(
        label: semanticLabel,
        button: true,
        selected: selected,
        enabled: onPressed != null,
        child: QuietIconButton(
          onPressed: onPressed,
          focusNode: focusNode,
          padding: const EdgeInsets.all(6),
          constraints: const BoxConstraints.tightFor(
            width: targetWidth,
            height: targetHeight,
          ),
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(
              Size(targetWidth, targetHeight),
            ),
            maximumSize: const WidgetStatePropertyAll(
              Size(targetWidth, targetHeight),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => palette.textMuted.withValues(
                alpha: selected || states.contains(WidgetState.hovered)
                    ? .20
                    : .12,
              ),
            ),
            overlayColor: WidgetStatePropertyAll(
              palette.primaryBright.withValues(alpha: .12),
            ),
            shape: const WidgetStatePropertyAll(CircleBorder()),
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color: selected || states.contains(WidgetState.focused)
                    ? palette.primaryBright
                    : Colors.transparent,
              ),
            ),
          ),
          icon: AppVectorGlyph(
            'swap',
            size: 16,
            color: onPressed == null
                ? palette.text.withValues(alpha: .45)
                : palette.text,
          ),
        ),
      ),
    );
  }
}
