import 'package:bdo_gathering_companion/domain/models.dart' show Catalog;
import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';

/// Keep the material list and camera independent of the optional spot guides.
/// Only an inspected material needs this lookup, never every row in the list.
class GatheringGuideLink extends StatefulWidget {
  const GatheringGuideLink({
    required this.material,
    required this.onOpen,
    super.key,
  });

  final String material;
  final ValueChanged<String> onOpen;

  @override
  State<GatheringGuideLink> createState() => _GatheringGuideLinkState();
}

class _GatheringGuideLinkState extends State<GatheringGuideLink> {
  late final _catalog = Catalog.shared();

  @override
  Widget build(BuildContext context) => FutureBuilder<Catalog>(
    future: _catalog,
    initialData: Catalog.sharedIfLoaded,
    builder: (context, snapshot) {
      final guides = snapshot.data?.guidesForLoot(widget.material);
      if (guides == null || guides.isEmpty) return const SizedBox.shrink();
      final count = guides.length;
      final chrome = context.mapChrome;
      final spots = count == 1 ? '1 spot' : '$count spots';
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: ResourceMapPill(
            quiet: true,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('open-material-gathering-guide'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => widget.onOpen(widget.material),
                child: Semantics(
                  button: true,
                  label: 'Open Gathering Map for ${widget.material}, $spots',
                  excludeSemantics: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BdoLocationPinIcon(size: 19, color: chrome.primary),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            'Gathering Map · $spots',
                            style: TextStyle(
                              color: chrome.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: chrome.primary,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
