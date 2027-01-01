import 'package:flutter/material.dart';

import '../../domain/gukbap_lab.dart';
import '../../visual/visual.dart';
import '../planner/planner_contracts.dart';
import 'availability_game_icon.dart';
import 'item_source_navigation_scope.dart';

/// Special meals use a finished bowl. The knowledge belongs to that bowl.
class GukbapKnowledgeLink extends StatelessWidget {
  const GukbapKnowledgeLink({required this.name, super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final meal = GukbapLab.find(name);
    if (meal == null) return const SizedBox.shrink();
    final teacher = GukbapLab.teachers[meal.baseName];
    final spec = context.visualTheme;
    if (teacher == null) {
      return const SizedBox.shrink();
    }
    final open = ItemSourceNavigationScope.maybeOf(context);
    final label = meal.special ? 'Base recipe knowledge' : 'Recipe knowledge';
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$label · ${teacher.energy} Energy',
          style: ItemDetailStyle.body(spec),
        ),
        TextButton.icon(
          key: ValueKey('gukbap-knowledge-${meal.name}'),
          style: TextButton.styleFrom(
            foregroundColor: ItemDetailStyle.accent(spec),
            textStyle: ItemDetailStyle.emphasis(spec),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: open == null
              ? null
              : () {
                  open(
                    PlannerMapLookupRequest(
                      materialName: meal.baseName,
                      source: PlannerMapLookupSource.npcVendors,
                      vendorId: teacher.id,
                    ),
                  );
                },
          icon: AvailabilityGameIcon(
            artwork: AvailabilityArtwork.npc,
            color: open == null
                ? spec.palette.textMuted
                : ItemDetailStyle.accent(spec),
          ),
          label: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${teacher.name} · ${teacher.village} '),
                if (open != null)
                  const WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(Icons.location_on_outlined, size: 17),
                  ),
              ],
            ),
            semanticsLabel: open == null
                ? '${teacher.name}, ${teacher.village}'
                : 'Show ${teacher.name} in ${teacher.village} on the Resource Map',
          ),
        ),
      ],
    );
  }
}
