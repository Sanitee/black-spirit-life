import 'package:bdo_map_core/bdo_map_core.dart';
import 'package:flutter/material.dart';

import '../../domain/gukbap_lab.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../visual/components/sculpted_panel.dart';
import '../../visual/visual.dart';
import '../planner/planner_contracts.dart';
import '../shared/item_source_navigation_scope.dart';

class GukbapWorkerButton extends StatelessWidget {
  const GukbapWorkerButton({required this.name, super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final guide = ItemSourceNavigationScope.guideOf(context);
    if (guide == null || GukbapLab.find(name) == null) {
      return const SizedBox.shrink();
    }
    return AnchoredPopover(
      overlayId: 'worker-setup:$name',
      preferredWidth: 426,
      maximumHeight: MediaQuery.sizeOf(context).height * .84,
      consumeOutsideTap: true,
      placement: AnchoredPopoverPlacement.beside,
      anchorBuilder: (context, toggle, showing) => AppButton(
        key: ValueKey('worker-setup:$name'),
        role: AppButtonRole.ingredientToggle,
        onPressed: toggle,
        selected: showing,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.hub_outlined, size: 17),
            SizedBox(width: 6),
            Text('Worker nodes'),
          ],
        ),
      ),
      popoverBuilder: (context, close) => guide(name, close),
    );
  }
}

// The Special recipes use a finished bowl. Resolve its inputs before looking
// up production sites. Only raw Rice is grown for the two rice preparations.
Map<String, List<BdoWorkerNode>> _sources(
  BdoResourceMapDataset map,
  GukbapMeal meal,
) {
  final inputs = {
    for (final item in meal.ingredients.keys)
      if (item == 'Cooked Rice' || item == 'Rice Flour') 'Rice' else item,
  };
  final groups = <String, List<BdoWorkerNode>>{};
  for (final site in map.workerNodes) {
    if (!site.isResourceNode) continue;
    final parent = map.workerNodesById[site.parentId];
    if (parent == null || !parent.linkIds.contains(site.id)) continue;
    for (final output in site.outputs) {
      if (output.isPrimary && inputs.contains(output.name)) {
        (groups[output.name] ??= []).add(site);
      }
    }
  }

  // Group the same fields together and keep the northern one first.
  for (final sites in groups.values) {
    sites.sort((a, b) {
      final cp = a.contributionPoints.compareTo(b.contributionPoints);
      if (cp != 0) return cp;
      final town = a.parentId!.compareTo(b.parentId!);
      return town != 0 ? town : b.location.z.compareTo(a.location.z);
    });
  }
  return {
    for (final crop in ['Rice', ...inputs.where((i) => i != 'Rice')])
      crop: ?groups[crop],
  };
}

class GukbapWorkerGuide extends StatefulWidget {
  const GukbapWorkerGuide({
    super.key,
    required this.name,
    required this.loadMap,
    required this.artwork,
    required this.open,
    required this.onClose,
  });
  final String name;
  final Future<BdoResourceMapDataset> Function() loadMap;
  final Widget Function(String, double) artwork;
  final OpenPlannerMapLookup open;
  final VoidCallback onClose;

  @override
  State<GukbapWorkerGuide> createState() => _GukbapWorkerGuideState();
}

class _GukbapWorkerGuideState extends State<GukbapWorkerGuide> {
  late final _data = widget.loadMap();

  @override
  Widget build(BuildContext context) {
    final selected = GukbapLab.find(widget.name)!;
    final meal = GukbapLab.find(selected.baseName)!;
    final theme = context.visualTheme;
    return SculptedPanel(
      title: 'Worker nodes',
      translucent: true,
      onClose: widget.onClose,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: FutureBuilder<BdoResourceMapDataset>(
          future: _data,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Map unavailable');
            final map = snapshot.data;
            if (map == null) {
              return const SizedBox(
                height: 76,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final groups = _sources(map, meal);
            if (groups.isEmpty) return const Text('No worker nodes found');
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in groups.entries) ...[
                  if (group.key != groups.keys.first)
                    Divider(
                      color: theme.palette.trim.withAlpha(95),
                      height: 21,
                    ),
                  _ingredient(context, map, group.key, group.value),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _ingredient(
    BuildContext context,
    BdoResourceMapDataset map,
    String crop,
    List<BdoWorkerNode> sites,
  ) {
    final theme = context.visualTheme;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        widget.artwork(crop, 34),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            crop,
            style: theme.typography.body.copyWith(
              color: theme.palette.text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final links = [
      for (final site in sites)
        _link(crop, site, map.workerNodesById[site.parentId]!, sites),
    ];
    return LayoutBuilder(
      builder: (context, space) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        if (space.maxWidth < 387 * scale) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              label,
              Wrap(spacing: 5, runSpacing: 5, children: links),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 164 * scale, child: label),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 5,
                children: links,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _link(
    String crop,
    BdoWorkerNode site,
    BdoWorkerNode parent,
    List<BdoWorkerNode> sites,
  ) {
    final fields = sites.where((s) => s.parentId == parent.id).toList();
    final suffix = switch (fields) {
      [_] => '',
      [final north, final south] when north.location.z != south.location.z =>
        site == north ? ' · North' : ' · South',
      _ => ' · ${fields.indexOf(site) + 1}',
    };
    final place = '${parent.name}$suffix';
    return AppButton(
      key: ValueKey('worker-map:${site.id}'),
      semanticLabel: 'Show $crop at $place on the map',
      tooltip: '$crop · ${site.contributionPoints} CP',
      role: AppButtonRole.ingredientToggle,
      minimumSize: const Size(0, 35),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      onPressed: () => widget.open(
        PlannerMapLookupRequest(
          materialName: crop,
          source: PlannerMapLookupSource.workerNodes,
          workerNodeId: site.id,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.location_on_outlined, size: 17),
          const SizedBox(width: 5),
          Flexible(child: Text(place, style: const TextStyle(fontSize: 14.5))),
        ],
      ),
    );
  }
}
