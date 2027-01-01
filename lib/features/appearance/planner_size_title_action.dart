import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/state/planner_application_controller.dart';
import '../../domain/state/planner_content_scale.dart';
import '../../domain/state/sakura_motion_settings.dart';
import '../../domain/state/water_motion_settings.dart';
import '../../visual/visual.dart';
import '../planner/planner_content_fit.dart';
import '../planner/planner_content_viewport.dart';
import 'content_size_popover.dart';
import 'content_size_title_action.dart';
import 'planner_appearance_popover.dart';

/// Preserves the Planner's title action and popup contract.
class PlannerSizeTitleAction extends StatelessWidget {
  const PlannerSizeTitleAction({
    required this.controller,
    required this.maximum,
    required this.onOpen,
    this.shortcutBuilder,
    this.plannerVisible = true,
    super.key,
  });
  final PlannerApplicationController controller;
  final ValueListenable<double> maximum;
  final VoidCallback onOpen;
  final ContentSizeShortcutBuilder? shortcutBuilder;
  final bool plannerVisible;
  static const triggerKey = ValueKey<String>('planner-size-title-action');
  @override
  Widget build(BuildContext context) {
    // The palette shortcut opens only the size control. Motion controls
    // remain in the full Appearance view, available with a primary click.
    if (shortcutBuilder != null || MediaQuery.disableAnimationsOf(context)) {
      return _action(animated: false);
    }
    final spec = context.visualTheme;
    return ListenableBuilder(
      listenable: spec.isWater
          ? controller.waterMotion
          : controller.sakuraMotion,
      builder: (context, _) => _action(
        animated: spec.isWater
            ? controller.waterMotion.value.forTheme(spec.id).animated
            : spec.isSakuraNightGarden &&
                  controller.sakuraMotion.value.animated,
      ),
    );
  }

  double _hiddenLimit(BuildContext context) {
    final theme = context.visualTheme;
    final geometry = theme.geometry;
    final window = MediaQuery.sizeOf(context);
    final bodyWidth =
        window.width -
        geometry.workspacePadding.horizontal -
        geometry.sidebarWidth -
        geometry.contentGap;
    return plannerContentMaximumScale(
      size: Size(bodyWidth, window.height),
      denseLayout: theme.usesDenseSplitLayout,
      textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
      queueBreakpoints: plannerQueueFitBreakpoints(context, controller.active),
    );
  }

  Widget _action({required bool animated}) => ContentSizeTitleAction(
    shortcutBuilder: shortcutBuilder,
    maximumWhenHidden: plannerVisible ? null : _hiddenLimit,
    scale: controller.plannerContentScale,
    maximum: maximum,
    label: animated ? 'Display settings' : 'Planner size',
    icon: animated ? Icons.settings_outlined : Icons.search_rounded,
    overlayId: 'planner-size',
    triggerKey: triggerKey,
    popoverKeys: const ContentSizePopoverKeys('planner-appearance'),
    // A motion panel can have four sliders at large system text sizes.
    // The overlay still shrink-wraps and scrolls on short screens.
    popoverMaxHeight: animated ? 520 : 360,
    onPreview: controller.previewPlannerContentScale,
    onCommit: controller.commitPlannerContentScale,
    onReset: () => controller.commitPlannerContentScale(1),
    onOpen: onOpen,
    popoverBuilder: (value, maximum, close) => animated
        ? ContentSizePopover(
            label: 'Interface size',
            keys: const ContentSizePopoverKeys('planner-appearance'),
            value: value,
            maximum: maximum,
            onChanged: controller.previewPlannerContentScale,
            onChangeEnd: controller.commitPlannerContentScale,
            onReset: () => controller.commitPlannerContentScale(1),
            onClose: close,
            additionalControls: PlannerMotionControls(controller),
          )
        : PlannerAppearancePopover(
            value: value,
            maximum: maximum,
            onChanged: controller.previewPlannerContentScale,
            onChangeEnd: controller.commitPlannerContentScale,
            onReset: () => controller.commitPlannerContentScale(1),
            onClose: close,
          ),
  );
}

/// One set of theme-specific settings for the legacy popover and the gallery.
class PlannerMotionControls extends StatelessWidget {
  const PlannerMotionControls(
    this.controller, {
    this.inline = false,
    super.key,
  });
  final PlannerApplicationController controller;
  final bool inline;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.visualTheme.isWater
        ? controller.waterMotion
        : controller.sakuraMotion,
    builder: (context, _) {
      final spec = context.visualTheme;
      final water = spec.isWater;
      final w = controller.waterMotion.value.forTheme(spec.id);
      final s = controller.sakuraMotion.value;
      final paused = water ? w.paused : s.paused;
      final animated = water ? w.animated : s.animated;
      final playing = animated && !paused;
      final textScale = MediaQuery.textScalerOf(
        context,
      ).scale(1).clamp(1.0, 2.0);
      final fieldHeight = textScale > 1.25 ? 52.0 : 40.0;
      void changeWater(WaterMotion value) =>
          controller.setWaterMotion(spec.id, value);
      Widget control(
        String name,
        int value,
        int min,
        int max,
        String label,
        ValueChanged<int> update,
      ) => Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  inline ? name.toUpperCase() : name,
                  style: inline ? _captionStyle(spec) : null,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: inline ? 14 : null,
                  color: water
                      ? spec.palette.primaryBright
                      : SakuraNightGardenSpec.paleBlossom,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (inline) const SizedBox(height: 2),
          SizedBox(
            height: inline ? fieldHeight : 32,
            child: AppSlider(
              key: ValueKey('${water ? 'water' : 'sakura'}-$name'),
              value: value.toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max - min,
              label: label,
              semanticLabel: name,
              onChanged: (v) => update(v.round()),
            ),
          ),
        ],
      );
      Widget action(
        String label,
        IconData icon,
        VoidCallback onPressed, {
        Key? key,
      }) => AppButton(
        key: key,
        role: AppButtonRole.icon,
        minimumSize: inline ? const Size(36, 34) : const Size(28, 28),
        padding: const EdgeInsets.all(4),
        semanticLabel: label,
        tooltip: inline ? label : null,
        onPressed: onPressed,
        child: Icon(icon, size: 17),
      );
      final heading = Text(
        inline
            ? (water ? 'WATER MOTION' : 'FALLING PETALS')
            : (water ? 'Water motion' : 'Falling petals'),
        style: inline
            ? _captionStyle(spec)
            : spec.typography.section.copyWith(
                fontSize: 16,
                color: spec.palette.text,
              ),
      );
      final actions = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          action(
            playing ? 'Pause animation' : 'Resume animation',
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            () => water
                ? changeWater(w.copyWith(animated: true, paused: playing))
                : controller.setSakuraMotion(
                    s.copyWith(animated: true, paused: playing),
                  ),
            key: inline ? const ValueKey('appearance-motion-toggle') : null,
          ),
          const SizedBox(width: 5),
          action(
            inline ? 'Reset motion' : 'Reset display settings',
            Icons.restart_alt_rounded,
            () {
              if (water) {
                final defaults = WaterMotion.defaultsFor(spec.id);
                changeWater(
                  w.copyWith(
                    paused: inline ? paused : false,
                    speed: defaults.speed,
                    strength: defaults.strength,
                  ),
                );
              } else {
                controller.setSakuraMotion(
                  SakuraMotionSettings(
                    animated: inline ? animated : true,
                    paused: inline && paused,
                  ),
                );
              }
              if (!inline) controller.commitPlannerContentScale(1);
            },
            key: inline ? const ValueKey('appearance-motion-reset') : null,
          ),
        ],
      );
      final sliders = <Widget>[
        if (water) ...[
          control(
            'Speed',
            w.speed,
            WaterMotion.minPercent,
            WaterMotion.maxPercent,
            '${(w.speed / 100).toStringAsFixed(2)}×',
            (v) => changeWater(w.copyWith(speed: v)),
          ),
          control(
            'Strength',
            w.strength,
            WaterMotion.minPercent,
            WaterMotion.maxPercent,
            '${w.strength}%',
            (v) => changeWater(w.copyWith(strength: v)),
          ),
        ] else ...[
          control(
            'Speed',
            s.speed,
            SakuraMotionSettings.minSpeed,
            SakuraMotionSettings.maxSpeed,
            '${(s.speed / 100).toStringAsFixed(2)}×',
            (v) => controller.setSakuraMotion(s.copyWith(speed: v)),
          ),
          control(
            'Size',
            s.size,
            SakuraMotionSettings.minSize,
            SakuraMotionSettings.maxSize,
            '${s.size}%',
            (v) => controller.setSakuraMotion(s.copyWith(size: v)),
          ),
          control(
            'Amount',
            s.amount,
            0,
            100,
            '${s.amount}%',
            (v) => controller.setSakuraMotion(s.copyWith(amount: v)),
          ),
        ],
      ];
      if (!inline) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Divider(height: 8),
            Row(
              children: [
                Expanded(child: heading),
                actions,
              ],
            ),
            const SizedBox(height: 6),
            ...sliders,
          ],
        );
      }
      return Wrap(
        spacing: 18,
        runSpacing: 12,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: 4),
              SizedBox(height: fieldHeight, child: actions),
            ],
          ),
          for (final slider in sliders)
            SizedBox(width: 140 * (1 + (textScale - 1) * .65), child: slider),
        ],
      );
    },
  );
}

TextStyle _captionStyle(ThemeSpec spec) => spec.typography.label.copyWith(
  color: spec.palette.text,
  fontSize: 12,
  fontWeight: FontWeight.w700,
);

/// Display the zoom that actually fits this window. A smaller window must
/// never overwrite the player's larger saved preference.
class PlannerSizeControl extends StatelessWidget {
  const PlannerSizeControl({
    required this.controller,
    required this.maximum,
    super.key,
  });

  final PlannerApplicationController controller;
  final double maximum;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: controller.plannerContentScale,
    builder: (context, requested, _) {
      final spec = context.visualTheme;
      final limit = PlannerContentScale.normalize(maximum);
      final effective = requested.clamp(1.0, limit);
      final percent = (effective * 100).round();
      final saved = (requested * 100).round();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('PLANNER SIZE', style: _captionStyle(spec))),
              Text(
                '$percent%',
                key: PlannerAppearancePopover.valueKey,
                style: spec.typography.body.copyWith(
                  color: spec.isIlluminatedLedger
                      ? spec.palette.text
                      : spec.palette.primaryBright,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(1) > 1.25
                      ? 52
                      : 40,
                  child: ContentSizeSlider(
                    sliderKey: PlannerAppearancePopover.sliderKey,
                    label: 'Planner size',
                    value: effective,
                    maximum: limit,
                    onChanged: controller.previewPlannerContentScale,
                    onChangeEnd: controller.commitPlannerContentScale,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppButton(
                key: PlannerAppearancePopover.resetKey,
                role: AppButtonRole.icon,
                minimumSize: const Size(36, 34),
                padding: const EdgeInsets.all(4),
                semanticLabel: 'Reset Planner size to 100%',
                tooltip: 'Reset Planner size to 100%',
                onPressed: requested == 1
                    ? null
                    : () => controller.commitPlannerContentScale(1),
                child: const Icon(Icons.restart_alt_rounded, size: 17),
              ),
            ],
          ),
          if (saved > percent || limit <= 1)
            Text(
              saved > percent
                  ? '$saved% saved for larger windows'
                  : 'Enlarge the window to zoom in',
              style: spec.typography.meta.copyWith(
                color: spec.palette.textMuted,
              ),
            ),
        ],
      );
    },
  );
}
