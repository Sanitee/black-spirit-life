import 'package:flutter/material.dart';

import 'resource_map_chrome_theme.dart';

class MapSearchClear extends StatelessWidget {
  const MapSearchClear({
    required this.controller,
    required this.onClear,
    this.enabled = true,
    super.key,
  });
  final TextEditingController controller;
  final VoidCallback onClear;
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
                child: MapQuietIconButton(
                  tooltip: 'Clear search',
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  padding: EdgeInsets.zero,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size(28, 28)),
                    maximumSize: WidgetStatePropertyAll(Size(28, 28)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: enabled ? onClear : null,
                  icon: const Icon(Icons.close, size: 13),
                ),
              ),
      );
}
