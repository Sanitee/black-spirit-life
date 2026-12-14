import 'package:flutter/material.dart';

import '../../visual/components/app_tooltip.dart';
import '../../visual/visual.dart';
import '../opportunities/opportunities_visuals.dart';

class OpenItemSearch extends StatelessWidget {
  const OpenItemSearch({
    required this.controller,
    required this.focusNode,
    required this.submit,
    this.onChanged,
    this.fontSize = 22,
    this.fontWeight = FontWeight.w600,
    this.showFocusUnderline = true,
    this.showIdleUnderline = false,
    this.hint = 'Find an item',
    this.onClear,
    this.clearButton,
    super.key,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback submit;
  final VoidCallback? onClear;
  final Widget? clearButton;
  final ValueChanged<String>? onChanged;
  final double fontSize;
  final FontWeight fontWeight;
  final bool showFocusUnderline;
  final bool showIdleUnderline;
  final String hint;
  @override
  Widget build(BuildContext context) {
    final spec = OpportunitiesVisualSpec.forAppearance(context.visualTheme);
    final searchIcon = Icon(
      Icons.search,
      size: 20,
      color: spec.palette.textMuted,
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onSubmitted: (_) => submit(),
      onChanged: onChanged,
      style: spec.typography.body.copyWith(
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: 1.25,
      ),
      cursorColor: spec.palette.primaryBright,
      decoration: InputDecoration(
        hintText: hint,
        suffixIcon:
            clearButton ??
            (onClear == null
                ? null
                : QuietIconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: onClear,
                  )),
        hintStyle: spec.typography.body.copyWith(
          fontSize: fontSize,
          color: spec.palette.textMuted,
          fontWeight: FontWeight.w400,
        ),
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        prefixIcon: searchIcon,
        prefixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 40,
        ),
        border: InputBorder.none,
        enabledBorder: showIdleUnderline
            ? UnderlineInputBorder(
                borderSide: BorderSide(
                  color: spec.palette.trimBright.withAlpha(105),
                ),
              )
            : InputBorder.none,
        focusedBorder: showFocusUnderline
            ? UnderlineInputBorder(
                borderSide: BorderSide(
                  color: spec.palette.primaryBright.withAlpha(130),
                ),
              )
            : InputBorder.none,
      ),
    );
  }
}
