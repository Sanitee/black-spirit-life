import 'package:bdo_craft_planner_flutter/visual/components/app_tooltip.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/window/app_title_bar_visual.dart';
import '../../shared/overlays/anchored_popover.dart';
import '../../visual/visual.dart';
import 'content_size_popover.dart';

/// Attach the existing size popup to a button with its own primary action.
typedef ContentSizeShortcutBuilder =
    Widget Function(FocusNode focus, VoidCallback toggle, bool isShowing);

/// A quiet title-strip affordance; only its open content observes live sizing.
class ContentSizeTitleAction extends StatefulWidget {
  const ContentSizeTitleAction({
    required this.scale,
    required this.label,
    this.heading,
    this.icon = Icons.search_rounded,
    required this.overlayId,
    required this.triggerKey,
    required this.popoverKeys,
    required this.onPreview,
    required this.onCommit,
    required this.onReset,
    required this.maximum,
    this.onOpen,
    this.shortcutBuilder,
    this.maximumWhenHidden,
    this.popoverBuilder,
    this.popoverMaxHeight = 360,
    super.key,
  });

  final ValueListenable<double> scale;
  final double popoverMaxHeight;
  final IconData icon;
  final String label;
  final String? heading;
  final String overlayId;
  final Key triggerKey;
  final ContentSizePopoverKeys popoverKeys;
  final ValueChanged<double> onPreview;
  final VoidCallback onCommit;
  final VoidCallback onReset;
  final Widget Function(double value, double maximum, VoidCallback close)?
  popoverBuilder;
  final ValueListenable<double> maximum;
  final VoidCallback? onOpen;
  final ContentSizeShortcutBuilder? shortcutBuilder;
  final double Function(BuildContext)? maximumWhenHidden;

  @override
  State<ContentSizeTitleAction> createState() => _ContentSizeTitleActionState();
}

class _ContentSizeTitleActionState extends State<ContentSizeTitleAction> {
  late final FocusNode _triggerFocus = FocusNode(debugLabel: widget.label);
  bool _open = false;

  void _openChanged(bool value) {
    _open = value;
    if (value) {
      widget.onOpen?.call();
    } else {
      widget.onCommit();
    }
  }

  @override
  void didUpdateWidget(ContentSizeTitleAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_open && !identical(oldWidget.scale, widget.scale)) {
      oldWidget.onCommit();
    }
  }

  @override
  void dispose() {
    // Removing the Planner title action also removes its portal. Preserve an
    // unfinished pointer/keyboard preview before the action disappears.
    if (_open) widget.onCommit();
    _triggerFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = context.visualTheme;
    final titleVisual = AppTitleBarVisualScope.maybeOf(context);
    // Ledger has pale reading surfaces but a navy title strip. Follow caption
    // foregrounds rather than taking its dark reading-text colour here.
    final foreground =
        titleVisual?.foreground ??
        (spec.isIlluminatedLedger
            ? const Color(0xFFFFF8EA)
            : spec.palette.text);
    return Padding(
      padding: widget.shortcutBuilder == null
          ? const EdgeInsets.only(right: 8)
          : EdgeInsets.zero,
      child: AnchoredPopover(
        overlayId: widget.overlayId,
        preferredWidth: 260,
        // Keep the percentage and close control beside the shortcut heading
        // as desktop text grows. Ordinary sizing keeps the compact 260 px.
        preferredWidthBuilder: widget.shortcutBuilder == null
            ? null
            : (context) =>
                  260 +
                  (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(
                        0,
                        16,
                      ) *
                      10,
        maximumHeight: widget.popoverMaxHeight,
        alignEnd: true,
        gap: 6,
        onOpenChanged: _openChanged,
        anchorBuilder: (context, toggle, isShowing) {
          void activate() {
            // The popup records this node for explicit close/Escape.
            // Outside pointer dismissal never requests focus back.
            _triggerFocus.requestFocus();
            toggle();
          }

          if (widget.shortcutBuilder case final shortcut?) {
            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.contextMenu): activate,
                const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                    activate,
              },
              child: shortcut(_triggerFocus, activate, isShowing),
            );
          }
          return SizedBox(
            width: 36,
            height: 40,
            child: Center(
              child: Semantics(
                expanded: isShowing,
                child: QuietIconButton(
                  key: widget.triggerKey,
                  focusNode: _triggerFocus,
                  tooltip: widget.label,
                  onPressed: activate,
                  style: ButtonStyle(
                    fixedSize: const WidgetStatePropertyAll(Size(36, 32)),
                    minimumSize: const WidgetStatePropertyAll(Size.zero),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                    foregroundColor: WidgetStatePropertyAll(foreground),
                    backgroundColor: WidgetStatePropertyAll(
                      isShowing
                          ? foreground.withValues(alpha: .12)
                          : Colors.transparent,
                    ),
                    overlayColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.pressed)) {
                        return foreground.withValues(alpha: .18);
                      }
                      if (states.contains(WidgetState.hovered) ||
                          states.contains(WidgetState.focused)) {
                        return foreground.withValues(alpha: .10);
                      }
                      return Colors.transparent;
                    }),
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    animationDuration:
                        MediaQuery.disableAnimationsOf(context) ||
                            MediaQuery.accessibleNavigationOf(context)
                        ? Duration.zero
                        : spec.motion.interactionDuration,
                  ),
                  icon: Icon(widget.icon, size: 18),
                ),
              ),
            ),
          );
        },
        popoverBuilder: (context, close) {
          // A retained, offstage page can still have its old window size.
          // Measure only while the popup is open, outside the slider listener.
          final limit = widget.maximumWhenHidden?.call(context);
          return AnimatedBuilder(
            animation: Listenable.merge([widget.scale, widget.maximum]),
            builder: (context, _) =>
                widget.popoverBuilder?.call(
                  widget.scale.value,
                  limit ?? widget.maximum.value,
                  close,
                ) ??
                ContentSizePopover(
                  label: widget.label,
                  heading: widget.heading,
                  keys: widget.popoverKeys,
                  value: widget.scale.value,
                  maximum: limit ?? widget.maximum.value,
                  onChanged: widget.onPreview,
                  onChangeEnd: widget.onCommit,
                  onReset: widget.onReset,
                  onClose: close,
                ),
          );
        },
      ),
    );
  }
}
