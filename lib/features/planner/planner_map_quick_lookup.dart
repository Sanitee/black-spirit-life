import 'package:flutter/material.dart';

import '../../shared/overlays/anchored_popover.dart';
import '../../visual/visual.dart';
import 'planner_contracts.dart';
import 'planner_keys.dart';
import 'planner_map_menu_presentation.dart';

enum _PlannerMapQuickAction {
  recipeCalculator,
  plannerTarget,
  npcVendors,
  manualGathering,
  workerNodes,
  addToGatherChecklist,
  addToPlannedNetwork,
}

/// Adds the planner's source-aware map menu to any material surface.
///
/// The availability resolver decides which actions are useful for the exact
/// selected material. This keeps Recipe Book ingredient rows and planner rows
/// on the same map-navigation, checklist, and worker-network pipeline.
class PlannerMapQuickLookupRegion extends StatefulWidget {
  const PlannerMapQuickLookupRegion({
    required this.materialName,
    required this.stableId,
    required this.externalActions,
    required this.child,
    this.resolveGatherDemand,
    this.plannerTarget,
    this.onSetPlannerTarget,
    this.targetContext = RecipeBookCallingContext.planner,
    this.openRecipeCalculator,
    super.key,
  });

  final String materialName;
  final String stableId;
  final PlannerExternalActions? externalActions;
  final VoidCallback? openRecipeCalculator;
  final Widget child;
  final PlannerTargetRequest? plannerTarget;
  final RecipeBookCallingContext targetContext;

  /// A recipe inside a dialog completes through its own navigation handler.
  /// Its parent must stay mounted until the menu returns a choice.
  final VoidCallback? onSetPlannerTarget;
  final PlannerGatherDemand? Function()? resolveGatherDemand;

  @override
  State<PlannerMapQuickLookupRegion> createState() =>
      _PlannerMapQuickLookupRegionState();
}

class _PlannerMapQuickLookupRegionState
    extends State<PlannerMapQuickLookupRegion> {
  @override
  Widget build(BuildContext context) {
    final actions = widget.externalActions;
    if (widget.onSetPlannerTarget == null &&
        widget.openRecipeCalculator == null &&
        (actions?.openPlannerTarget == null || widget.plannerTarget == null) &&
        (actions?.resolveMapLookup == null ||
            (actions?.openMapLookup == null &&
                actions?.addToGatherChecklist == null &&
                actions?.addToPlannedNetwork == null))) {
      return widget.child;
    }
    return MouseRegion(
      cursor: SystemMouseCursors.contextMenu,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapDown: (details) {
          _showMenu(globalPosition: details.globalPosition);
        },
        onLongPressStart: (details) {
          _showMenu(globalPosition: details.globalPosition);
        },
        child: widget.child,
      ),
    );
  }

  Future<void> _showMenu({required Offset globalPosition}) async {
    Tooltip.dismissAllToolTips();
    final resolver = widget.externalActions?.resolveMapLookup;
    final opener = widget.externalActions?.openMapLookup;
    final canSetTarget =
        widget.onSetPlannerTarget != null ||
        (widget.plannerTarget != null &&
            widget.externalActions?.openPlannerTarget != null);
    var availability = PlannerMapLookupAvailability(
      materialName: widget.materialName,
    );
    if (resolver != null) {
      try {
        availability = await resolver(widget.materialName);
      } on Object {
        if (!canSetTarget && widget.openRecipeCalculator == null) return;
      }
    }
    if (!mounted) return;
    final canOpenNpcVendors = availability.hasNpcVendors && opener != null;
    final canOpenManual = availability.hasManualGathering && opener != null;
    final canOpenWorker = availability.hasWorkerNodes && opener != null;
    final canAddToChecklist =
        (availability.hasManualGathering || availability.hasWorkerNodes) &&
        widget.externalActions?.addToGatherChecklist != null;
    final canAddToPlannedNetwork =
        availability.hasWorkerNodes &&
        widget.externalActions?.addToPlannedNetwork != null;
    if (widget.openRecipeCalculator == null &&
        !canSetTarget &&
        !canOpenNpcVendors &&
        !canOpenManual &&
        !canOpenWorker &&
        !canAddToChecklist &&
        !canAddToPlannedNetwork) {
      return;
    }

    final npcVendorDetail =
        '${availability.npcVendorCount} mapped vendor '
        '${availability.npcVendorCount == 1 ? 'location' : 'locations'}';
    final manualDetail = availability.manualLocationCount > 0
        ? '${availability.manualLocationCount} mapped '
              '${availability.manualLocationCount == 1 ? 'location' : 'locations'}'
        : 'Open this material on the map';
    final manualActionLabel = availability.manualLocationCount > 0
        ? 'Show gathering locations'
        : 'Show source on map';
    const checklistDetail = 'Keep it in your map checklist';
    final plannedNetworkDetail = availability.workerNodeCount > 0
        ? '${availability.workerNodeCount} worker '
              '${availability.workerNodeCount == 1 ? 'node' : 'nodes'} available'
        : 'Worker nodes available';

    if (widget.onSetPlannerTarget == null) {
      AppOverlayCoordinatorScope.maybeOf(context)?.dismissTop();
    }
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay?.context.findRenderObject();
    if (overlay is! RenderBox || !overlay.hasSize) return;
    final spec = context.visualTheme;
    final menuWidth = plannerMapLookupMenuWidth(
      context: context,
      viewportSize: overlay.size,
      actionLabels: <String>[
        if (widget.openRecipeCalculator != null) 'Recipe calculator',
        if (canSetTarget) widget.targetContext.targetLabel,
        if (canOpenNpcVendors) 'Show NPC vendors',
        if (canOpenManual) manualActionLabel,
        if (canOpenWorker) 'Show worker nodes',
        if (canAddToChecklist) 'Add to to-do list',
        if (canAddToPlannedNetwork) 'Add to planned network',
      ],
      actionDetails: <String>[
        if (canOpenNpcVendors) npcVendorDetail,
        if (canOpenManual) manualDetail,
        if (canAddToChecklist) checklistDetail,
        if (canAddToPlannedNetwork || canOpenWorker) plannedNetworkDetail,
      ],
    );
    final selected = await showMenu<_PlannerMapQuickAction>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      color: spec.palette.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      constraints: widget.onSetPlannerTarget == null
          ? BoxConstraints.tightFor(width: menuWidth)
          : BoxConstraints(maxWidth: menuWidth),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(spec.geometry.cardRadius),
        side: BorderSide(color: spec.palette.trim.withAlpha(132)),
      ),
      items: <PopupMenuEntry<_PlannerMapQuickAction>>[
        if (widget.openRecipeCalculator != null)
          PopupMenuItem(
            value: _PlannerMapQuickAction.recipeCalculator,
            child: Row(
              children: [
                const Icon(Icons.calculate_outlined, size: 22),
                const SizedBox(width: 10),
                Flexible(
                  child: Text('Recipe calculator', style: spec.typography.body),
                ),
              ],
            ),
          ),
        if (canSetTarget)
          PopupMenuItem<_PlannerMapQuickAction>(
            value: _PlannerMapQuickAction.plannerTarget,
            child: Row(
              children: [
                const Icon(Icons.playlist_add_check, size: 22),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    widget.targetContext.targetLabel,
                    style: spec.typography.body,
                  ),
                ),
              ],
            ),
          ),
        if (canOpenNpcVendors)
          PopupMenuItem<_PlannerMapQuickAction>(
            key: PlannerActionKeys.mapLookupAction(
              widget.stableId,
              PlannerMapLookupSource.npcVendors.name,
            ),
            value: _PlannerMapQuickAction.npcVendors,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PlannerMapMenuLabel(
              emblem: PlannerMapEmblem.npc,
              label: 'Show NPC vendors',
              detail: npcVendorDetail,
            ),
          ),
        if (canOpenNpcVendors && canOpenManual)
          const PopupMenuDivider(height: 1),
        if (canOpenManual)
          PopupMenuItem<_PlannerMapQuickAction>(
            key: PlannerActionKeys.mapLookupAction(
              widget.stableId,
              PlannerMapLookupSource.manualGathering.name,
            ),
            value: _PlannerMapQuickAction.manualGathering,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PlannerMapMenuLabel(
              emblem: PlannerMapEmblem.gathering,
              label: manualActionLabel,
              detail: manualDetail,
            ),
          ),
        if (canOpenWorker)
          PopupMenuItem<_PlannerMapQuickAction>(
            key: PlannerActionKeys.mapLookupAction(
              widget.stableId,
              PlannerMapLookupSource.workerNodes.name,
            ),
            value: _PlannerMapQuickAction.workerNodes,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PlannerMapMenuLabel(
              emblem: PlannerMapEmblem.network,
              label: 'Show worker nodes',
              detail: plannedNetworkDetail,
            ),
          ),
        if ((canOpenNpcVendors || canOpenManual || canOpenWorker) &&
            (canAddToChecklist || canAddToPlannedNetwork))
          const PopupMenuDivider(height: 1),
        if (canAddToChecklist)
          PopupMenuItem<_PlannerMapQuickAction>(
            key: PlannerActionKeys.mapLookupAction(
              widget.stableId,
              'addToGatherChecklist',
            ),
            value: _PlannerMapQuickAction.addToGatherChecklist,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: const PlannerMapMenuLabel(
              emblem: PlannerMapEmblem.checklist,
              label: 'Add to to-do list',
              detail: checklistDetail,
            ),
          ),
        if (canAddToChecklist && canAddToPlannedNetwork)
          const PopupMenuDivider(height: 1),
        if (canAddToPlannedNetwork)
          PopupMenuItem<_PlannerMapQuickAction>(
            key: PlannerActionKeys.mapLookupAction(
              widget.stableId,
              'addToPlannedNetwork',
            ),
            value: _PlannerMapQuickAction.addToPlannedNetwork,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PlannerMapMenuLabel(
              emblem: PlannerMapEmblem.network,
              label: 'Add to planned network',
              detail: plannedNetworkDetail,
            ),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    if (selected == _PlannerMapQuickAction.recipeCalculator) {
      widget.openRecipeCalculator?.call();
      return;
    }
    if (selected == _PlannerMapQuickAction.plannerTarget) {
      if (widget.onSetPlannerTarget case final setTarget?) {
        setTarget();
        return;
      }
      final target = widget.plannerTarget;
      if (target != null) {
        widget.externalActions?.openPlannerTarget?.call(target);
      }
      return;
    }
    if (selected == _PlannerMapQuickAction.addToGatherChecklist) {
      widget.externalActions?.addToGatherChecklist?.call(
        PlannerGatherChecklistRequest(
          availability: availability,
          demand: widget.resolveGatherDemand?.call(),
        ),
      );
      return;
    }
    if (selected == _PlannerMapQuickAction.addToPlannedNetwork) {
      widget.externalActions?.addToPlannedNetwork?.call(availability);
      return;
    }
    final source = switch (selected) {
      _PlannerMapQuickAction.npcVendors => PlannerMapLookupSource.npcVendors,
      _PlannerMapQuickAction.workerNodes => PlannerMapLookupSource.workerNodes,
      _ => PlannerMapLookupSource.manualGathering,
    };
    opener?.call(
      PlannerMapLookupRequest(
        materialName: availability.materialName,
        resourceId: availability.resourceIdFor(source),
        source: source,
      ),
    );
  }
}
