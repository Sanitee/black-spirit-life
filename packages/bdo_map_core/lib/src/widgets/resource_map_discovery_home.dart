import 'package:flutter/material.dart';

import 'resource_map_chrome_theme.dart';
import 'resource_map_field_desk.dart';
import 'resource_map_glass_pane.dart';
import 'resource_map_menu_artwork.dart';
import 'resource_map_panel_metrics.dart';

/// Primary map destinations and a bottom-aligned tools disclosure.
class ResourceMapDiscoveryHome extends StatefulWidget {
  const ResourceMapDiscoveryHome({
    super.key,
    required this.onFindMaterial,
    required this.onWorkerIncome,
    required this.onSaved,
    required this.onTodoList,
    required this.onPlanMaterials,
    required this.onBrowseWorkerNodes,
    required this.onSetup,
    this.search,
    this.deskBuilder,
    this.compactActions = false,
    this.onHouses,
    this.onPlannerNeeds,
    this.selectedAction,
    this.planArtwork,
  });

  final VoidCallback onFindMaterial;
  final VoidCallback onWorkerIncome;
  final VoidCallback onSaved;
  final VoidCallback onTodoList;
  final VoidCallback onPlanMaterials;
  final VoidCallback onBrowseWorkerNodes;
  final VoidCallback onSetup;
  final VoidCallback? onHouses;
  final VoidCallback? onPlannerNeeds;
  final String? selectedAction;
  final Widget? planArtwork;
  final Widget? search;
  final bool compactActions;

  /// The desktop host places the two sections on separate glass surfaces.
  final Widget Function(Widget menu, Widget tools)? deskBuilder;

  @override
  State<ResourceMapDiscoveryHome> createState() =>
      _ResourceMapDiscoveryHomeState();
}

class _ResourceMapDiscoveryHomeState extends State<ResourceMapDiscoveryHome> {
  bool _moreToolsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final chrome = context.mapChrome;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    const duration = Duration(milliseconds: 180);
    final destinations = <Widget>[
      _DiscoveryAction(
        compact: widget.compactActions,
        key: const ValueKey('resource-map-home-find-material'),
        artwork: ResourceMapMenuArtworkKind.materials,
        title: 'Materials',
        selected: widget.selectedAction == 'find-material',
        onPressed: widget.onFindMaterial,
      ),
      _DiscoveryAction(
        compact: widget.compactActions,
        key: const ValueKey('resource-map-home-worker-income'),
        artwork: ResourceMapMenuArtworkKind.income,
        title: widget.planArtwork == null ? 'Workers' : 'Plan',
        customArtwork: widget.planArtwork,
        selected: widget.selectedAction == 'worker-income',
        onPressed: widget.onWorkerIncome,
      ),
      if (widget.onHouses case final onHouses?) ...[
        _DiscoveryAction(
          compact: widget.compactActions,
          key: const ValueKey('resource-map-home-houses'),
          artwork: ResourceMapMenuArtworkKind.houses,
          title: 'Houses',
          selected: widget.selectedAction == 'houses',
          onPressed: onHouses,
        ),
      ],
      _DiscoveryAction(
        compact: widget.compactActions,
        key: const ValueKey('resource-map-home-saved'),
        artwork: ResourceMapMenuArtworkKind.saved,
        title: 'Saved',
        selected: widget.selectedAction == 'saved',
        onPressed: widget.onSaved,
      ),
      _DiscoveryAction(
        compact: widget.compactActions,
        key: const ValueKey('resource-map-home-checklist'),
        artwork: ResourceMapMenuArtworkKind.checklist,
        title: 'To-do list',
        selected: widget.selectedAction == 'checklist',
        onPressed: widget.onTodoList,
      ),
    ];
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.search case final search?) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: chrome.softOutline)),
            ),
            child: search,
          ),
          SizedBox(height: MediaQuery.sizeOf(context).height < 740 ? 10 : 18),
        ],
        if (widget.compactActions)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 4,
            children: destinations,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 1,
            children: destinations,
          ),
      ],
    );
    final docked = widget.deskBuilder != null;
    final disclosure = Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        expanded: _moreToolsExpanded,
        child: TextButton.icon(
          key: const ValueKey('resource-map-home-more-tools'),
          onPressed: () =>
              setState(() => _moreToolsExpanded = !_moreToolsExpanded),
          style: TextButton.styleFrom(
            foregroundColor: docked ? chrome.text : chrome.muted,
            backgroundColor: Colors.transparent,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: chrome.headingStyle(
              fontSize: ResourceMapPanelMetrics.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          icon: SizedBox(
            width: docked ? 36 : 17,
            child: reducedMotion
                ? Icon(
                    _moreToolsExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 17,
                  )
                : AnimatedRotation(
                    turns: _moreToolsExpanded ? 0.5 : 0,
                    duration: duration,
                    child: const Icon(Icons.expand_more, size: 17),
                  ),
          ),
          label: Text(
            'More tools',
            style: docked
                ? resourceMapNavLettering(
                    chrome.text,
                    17,
                  ).merge(ResourceMapFieldDesk.toolsText)
                : null,
          ),
        ),
      ),
    );
    final tools = reducedMotion
        ? _buildMoreTools()
        : AnimatedSize(
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: _buildMoreTools(),
          );
    if (widget.deskBuilder case final buildDesk?) {
      return buildDesk(
        actions,
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [disclosure, tools],
        ),
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (!bounds.hasBoundedHeight) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                actions,
                const SizedBox(height: 10),
                disclosure,
                tools,
              ],
            );
          }
          // Keep both the disclosure and the opacity control below it reachable.
          // On a short map the two lists scroll independently when tools are open.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ResourceMapGlassPane.navigationViewport(
                  context,
                  sideInset: ResourceMapFieldDesk.sideInset,
                  child: SingleChildScrollView(
                    primary: false,
                    key: const ValueKey('resource-map-field-desk-scroll'),
                    child: actions,
                  ),
                ),
              ),
              disclosure,
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: bounds.maxHeight * .48),
                child: SingleChildScrollView(primary: false, child: tools),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMoreTools() => _moreToolsExpanded
      ? Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onPlannerNeeds case final onPlannerNeeds?)
              _DiscoveryAction(
                secondary: true,
                key: const ValueKey('resource-map-home-plan-needs'),
                artwork: ResourceMapMenuArtworkKind.plan,
                title: 'Needed for your plan',
                onPressed: onPlannerNeeds,
              ),
            _DiscoveryAction(
              secondary: true,
              key: const ValueKey('resource-map-home-plan-materials'),
              artwork: ResourceMapMenuArtworkKind.plan,
              title: 'Plan materials',
              onPressed: widget.onPlanMaterials,
            ),
            _DiscoveryAction(
              secondary: true,
              key: const ValueKey('resource-map-home-browse-nodes'),
              artwork: ResourceMapMenuArtworkKind.findNodes,
              title: 'Browse worker nodes',
              onPressed: widget.onBrowseWorkerNodes,
            ),
            _DiscoveryAction(
              secondary: true,
              key: const ValueKey('resource-map-home-setup'),
              artwork: ResourceMapMenuArtworkKind.connections,
              title: 'Your setup',
              onPressed: widget.onSetup,
            ),
          ],
        )
      : const SizedBox.shrink();
}

class _DiscoveryAction extends StatefulWidget {
  const _DiscoveryAction({
    super.key,
    required this.artwork,
    required this.title,
    required this.onPressed,
    this.selected = false,
    this.secondary = false,
    this.compact = false,
    this.customArtwork,
  });

  final ResourceMapMenuArtworkKind artwork;
  final String title;
  final VoidCallback onPressed;
  final bool selected;
  final bool secondary, compact;
  final Widget? customArtwork;

  @override
  State<_DiscoveryAction> createState() => _DiscoveryActionState();
}

class _DiscoveryActionState extends State<_DiscoveryAction> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final chrome = context.mapChrome;
    const atelier = bool.fromEnvironment('BSL_ATELIER_TRIAL', defaultValue: true);
    final time =
        atelier &&
            !MediaQuery.disableAnimationsOf(context) &&
            !MediaQuery.accessibleNavigationOf(context)
        ? const Duration(milliseconds: 220)
        : Duration.zero;
    final highlighted = widget.selected || _hovered || _focused;
    final labelColor = highlighted ? chrome.ink : chrome.text;
    final action = Semantics(
      button: true,
      label: widget.compact ? widget.title : null,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onPressed,
        onHover: (value) => setState(() => _hovered = value),
        onFocusChange: (value) => setState(() => _focused = value),
        borderRadius: BorderRadius.circular(atelier ? 12 : 5),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: AnimatedContainer(
          duration: time,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(atelier ? 12 : 5),
            border: atelier
                ? Border.all(
                    color: chrome.accent.withValues(
                      alpha: highlighted ? .46 : 0,
                    ),
                  )
                : null,
            gradient: highlighted
                ? LinearGradient(
                    colors: [
                      chrome.primary.withValues(alpha: .23),
                      chrome.primary.withValues(alpha: 0),
                    ],
                  )
                : null,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: widget.compact
                  ? 40
                  : widget.secondary
                  ? 40
                  : MediaQuery.sizeOf(context).height < 740
                  ? 42
                  : 50,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? 2 : 4,
                vertical: 3,
              ),
              child: Row(
                mainAxisSize: widget.compact
                    ? MainAxisSize.min
                    : MainAxisSize.max,
                children: [
                  AnimatedScale(
                    duration: time,
                    curve: Curves.easeOutCubic,
                    scale: atelier && highlighted ? 1.06 : 1,
                    child: Container(
                      width: widget.secondary ? 28 : 34,
                      height: widget.secondary ? 28 : 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: chrome.controlInset.withValues(
                          alpha: .42 * chrome.materialOpacity,
                        ),
                        border: Border.all(
                          color: chrome.accent.withValues(
                            alpha: highlighted ? .72 : .32,
                          ),
                        ),
                      ),
                      child: SizedBox.square(
                        dimension: widget.secondary ? 22 : 26,
                        child: widget.customArtwork != null
                            ? ClipOval(child: widget.customArtwork)
                            : ResourceMapMenuArtwork(
                                kind: widget.artwork,
                                size: widget.secondary ? 22 : 26,
                              ),
                      ),
                    ),
                  ),
                  if (!widget.compact)
                    SizedBox(width: widget.secondary ? 8 : 11),
                  if (!widget.compact)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.only(top: 4, bottom: 3),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: highlighted
                                  ? chrome.accent
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                        child: Text(
                          widget.title,
                          style: widget.secondary
                              ? TextStyle(
                                  color: labelColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                )
                              : resourceMapNavLettering(labelColor, 19),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return widget.compact
        ? Tooltip(
            message: widget.title,
            excludeFromSemantics: true,
            child: action,
          )
        : action;
  }
}
