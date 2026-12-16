import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/state/planner_application_controller.dart';
import '../../domain/state/sakura_motion_settings.dart';
import '../../domain/state/water_motion_settings.dart';
import '../../visual/visual.dart';
import 'content_size_popover.dart';
import 'content_size_title_action.dart';
import 'planner_appearance_popover.dart';

/// Preserves the Planner's title action and popup contract.
class PlannerSizeTitleAction extends StatelessWidget {
  const PlannerSizeTitleAction({
    required this.controller,
    required this.maximum,
    required this.onOpen,
    super.key,
  });
  final PlannerApplicationController controller;
  final ValueListenable<double> maximum;
  final VoidCallback onOpen;
  static const triggerKey = ValueKey<String>('planner-size-title-action');
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.visualTheme.isWater
        ? controller.waterMotion
        : controller.sakuraMotion,
    builder: (context, _) {
      final spec = context.visualTheme;
      final animated = spec.isWater
          ? controller.waterMotion.value.forTheme(spec.id).animated
          : spec.isSakuraNightGarden && controller.sakuraMotion.value.animated;
      return ContentSizeTitleAction(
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
                additionalControls: _MotionControls(controller),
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
    },
  );
}

class _MotionControls extends StatelessWidget {
  const _MotionControls(this.controller);
  final PlannerApplicationController controller;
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
              Expanded(child: Text(name)),
              Text(
                label,
                style: TextStyle(
                  color: water
                      ? spec.palette.primaryBright
                      : SakuraNightGardenSpec.paleBlossom,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(
            height: 32,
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
      Widget action(String label, IconData icon, VoidCallback onPressed) =>
          AppButton(
            role: AppButtonRole.icon,
            minimumSize: const Size(28, 28),
            padding: const EdgeInsets.all(4),
            semanticLabel: label,
            onPressed: onPressed,
            child: Icon(icon, size: 17),
          );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  water ? 'Water motion' : 'Falling petals',
                  style: spec.typography.section.copyWith(
                    fontSize: 16,
                    color: spec.palette.text,
                  ),
                ),
              ),
              action(
                paused ? 'Resume animation' : 'Pause animation',
                paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                () => water
                    ? changeWater(w.copyWith(paused: !paused))
                    : controller.setSakuraMotion(s.copyWith(paused: !paused)),
              ),
              const SizedBox(width: 5),
              action('Reset display settings', Icons.restart_alt_rounded, () {
                if (water) {
                  final defaults = WaterMotion.defaultsFor(spec.id);
                  changeWater(
                    w.copyWith(
                      paused: false,
                      speed: defaults.speed,
                      strength: defaults.strength,
                    ),
                  );
                } else {
                  controller.setSakuraMotion(
                    const SakuraMotionSettings(animated: true),
                  );
                }
                controller.commitPlannerContentScale(1);
              }),
            ],
          ),
          const SizedBox(height: 6),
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
        ],
      );
    },
  );
}
