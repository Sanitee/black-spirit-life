import 'package:flutter/material.dart';

/// Monochrome glyphs from the in-game Processing toolbar, in menu order.
/// The caption carries the accessible name and remains usable on its own
/// for residence recipes, exchanges and custom methods.
class ProcessingMethodLabel extends StatelessWidget {
  const ProcessingMethodLabel(
    this.label, {
    required this.style,
    this.textKey,
    this.maxLines,
    super.key,
  });

  final String label;
  final TextStyle style;
  final Key? textKey;
  final int? maxLines;

  static const _font = 'BSLProcessing';
  static IconData? iconFor(String label) =>
      switch (label.trim().replaceAll('_', ' ').toLowerCase()) {
        'shaking' => const IconData(0xe001, fontFamily: _font),
        'grinding' => const IconData(0xe002, fontFamily: _font),
        'chopping' => const IconData(0xe003, fontFamily: _font),
        'drying' => const IconData(0xe004, fontFamily: _font),
        'filtering' || 'thinning' => const IconData(0xe005, fontFamily: _font),
        'heating' => const IconData(0xe006, fontFamily: _font),
        'repair' => const IconData(0xe007, fontFamily: _font),
        'simple alchemy' => const IconData(0xe008, fontFamily: _font),
        'simple cooking' => const IconData(0xe009, fontFamily: _font),
        'imperial cooking' ||
        'imperial cuisine' => const IconData(0xe00a, fontFamily: _font),
        'imperial alchemy' => const IconData(0xe00b, fontFamily: _font),
        'guild processing' => const IconData(0xe00c, fontFamily: _font),
        'manufacture' ||
        'manufacturing' => const IconData(0xe00d, fontFamily: _font),
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final caption = Text(
      label,
      key: textKey,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: style,
    );
    final icon = iconFor(label);
    if (icon == null) return caption;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Icon(
            icon,
            color: style.color,
            size: MediaQuery.textScalerOf(context).scale(18).clamp(16, 32),
            applyTextScaling: false,
          ),
        ),
        const SizedBox(width: 5),
        Flexible(child: caption),
      ],
    );
  }
}
