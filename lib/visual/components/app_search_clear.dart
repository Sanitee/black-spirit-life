import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import 'app_tooltip.dart';
import 'app_vector_glyph.dart';

/// Shared mouse/keyboard clear control. Never adds a hover popup.
class AppSearchClear extends StatelessWidget {
  const AppSearchClear({
    required this.controller,
    required this.onClear,
    this.semanticLabel = 'Clear search',
    this.enabled = true,
    super.key,
  });

  final TextEditingController controller;
  final VoidCallback onClear;
  final String semanticLabel;
  final bool enabled;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ExcludeFocus(
                    child: Semantics(
                      container: true,
                      label: semanticLabel,
                      button: true,
                      child: QuietIconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        style: const ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(Size(28, 28)),
                          maximumSize: WidgetStatePropertyAll(Size(28, 28)),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: enabled ? onClear : null,
                        icon: AppVectorGlyph(
                          'close',
                          size: 13,
                          color: context.visualTheme.palette.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
      );
}
