import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/models/craft_mode.dart';
import '../../visual/visual.dart';
import '../shared/profile_game_icon.dart';
import 'profile_presentation.dart';

typedef ProfileMasteryFieldBuilder =
    Widget Function(CraftMode mode, String value);

/// Presentation only: yields and mastery commits stay in the existing controller.
class ProfileMasteryControls extends StatelessWidget {
  const ProfileMasteryControls({
    required this.alchemyMastery,
    required this.cookingMastery,
    required this.processingMastery,
    required this.alchemyYield,
    required this.massBatch,
    required this.useMassProcessing,
    required this.onMassProcessingChanged,
    required this.fieldBuilder,
    required this.timeBuilder,
    super.key,
  });

  final String alchemyMastery;
  final String cookingMastery;
  final String processingMastery;
  final String alchemyYield;
  final int massBatch;
  final bool useMassProcessing;
  final VoidCallback onMassProcessingChanged;
  final ProfileMasteryFieldBuilder fieldBuilder;
  final Widget Function(CraftMode) timeBuilder;

  static const _minGap = 12.0;
  static double _minimumGroupWidth(TextScaler scaler) =>
      64 + 100 * (scaler.scale(16) / 16);
  static double minimumRowWidth(TextScaler scaler) =>
      3 * _minimumGroupWidth(scaler) + 2 * _minGap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final scale = scaler.scale(16) / 16;
      final minimumGroupWidth = _minimumGroupWidth(scaler);
      final gap = ((constraints.maxWidth - 3 * minimumGroupWidth) / 2).clamp(
        _minGap,
        18.0,
      );
      final columns = ((constraints.maxWidth + gap) / (minimumGroupWidth + gap))
          .floor()
          .clamp(1, 3);
      final groupWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
      final groups = [
        (CraftMode.alchemy, 'Alchemy', ProfileArtwork.alchemy, alchemyMastery),
        (CraftMode.cooking, 'Cooking', ProfileArtwork.cooking, cookingMastery),
        (
          CraftMode.processing,
          'Processing',
          ProfileArtwork.processing,
          processingMastery,
        ),
      ];
      const stoneLabel = 'Mass processing stone';
      final stoneStyle = ProfileTypography.label(context);
      final stoneWidth = TextPainter.computeWidth(
        text: TextSpan(text: stoneLabel, style: stoneStyle),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      );
      final stone = FocusTraversalOrder(
        order: const NumericFocusOrder(4),
        child: InkWell(
          key: const ValueKey<String>('D05'),
          onTap: onMassProcessingChanged,
          child: Semantics(
            label: stoneLabel,
            checked: useMassProcessing,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    useMassProcessing
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank,
                    size: 18,
                    color: context.visualTheme.palette.primaryBright,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      stoneWidth + 25 <=
                              math.min(groupWidth, 64 + scaler.scale(124))
                          ? stoneLabel
                          : 'Mass stone',
                      style: stoneStyle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final resultCells = <Widget>[
        _MasteryResult(
          artwork: ProfileArtwork.alchemy,
          label: 'Expected output',
          value: alchemyYield,
          unit: '/ craft',
        ),
        _MasteryResult(
          artwork: ProfileArtwork.processing,
          label: 'Mass batch',
          value: useMassProcessing ? '$massBatch' : 'Off',
          unit: useMassProcessing ? 'recipes' : '',
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: gap,
            runSpacing: 18,
            // A wrapped skill name must not push its input below the others.
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              for (var index = 0; index < groups.length; index++)
                SizedBox(
                  width: groupWidth,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (index % columns != 0)
                        Positioned(
                          left: -gap / 2,
                          top: 0,
                          bottom: 0,
                          child: ColoredBox(
                            color: context.visualTheme.palette.trim.withValues(
                              alpha: .65,
                            ),
                            child: const SizedBox(width: 1),
                          ),
                        ),
                      _MasteryGroup(
                        title: groups[index].$2,
                        artwork: groups[index].$3,
                        setting: groups[index].$1 == CraftMode.processing
                            ? stone
                            : FocusTraversalOrder(
                                order: NumericFocusOrder(3.1 + index / 10),
                                child: timeBuilder(groups[index].$1),
                              ),
                        child: FocusTraversalOrder(
                          order: NumericFocusOrder((index + 1).toDouble()),
                          child: fieldBuilder(
                            groups[index].$1,
                            groups[index].$4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          ProfileResultFrame(
            key: const ValueKey('profile-mastery-results'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: LayoutBuilder(
              builder: (context, resultConstraints) {
                if (resultConstraints.maxWidth < 380 * scale) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      resultCells[0],
                      const SizedBox(height: 18),
                      resultCells[1],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: resultCells[0]),
                    const SizedBox(width: 24),
                    Expanded(child: resultCells[1]),
                  ],
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class _MasteryGroup extends StatelessWidget {
  const _MasteryGroup({
    required this.title,
    required this.artwork,
    required this.child,
    required this.setting,
  });

  final String title;
  final ProfileArtwork artwork;
  final Widget child;
  final Widget setting;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return Column(
      key: ValueKey('craft-skill:$title'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 64),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: ProfileTypography.group(context)),
              const SizedBox(height: 3),
              Text('Mastery', style: ProfileTypography.label(context)),
            ],
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          height: math.max(52, scaler.scale(16) * 22 / 16 + 16),
          child: Row(
            children: [
              ProfileIconInlay(artwork: artwork),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: scaler.scale(124)),
                  child: child,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: scaler.scale(32),
              maxWidth: 64 + scaler.scale(124),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: setting,
            ),
          ),
        ),
      ],
    );
  }
}

class _MasteryResult extends StatelessWidget {
  const _MasteryResult({
    required this.artwork,
    required this.label,
    required this.value,
    required this.unit,
  });

  final ProfileArtwork artwork;
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) => Column(
    key: ValueKey('profile-output:${artwork.name}'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 47),
        child: Text(label, style: ProfileTypography.label(context)),
      ),
      const SizedBox(height: 3),
      Row(
        key: ValueKey('profile-result:${artwork.name}'),
        children: [
          ProfileIcon(artwork: artwork, size: 36),
          const SizedBox(width: 11),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: value,
                children: [
                  if (unit.isNotEmpty)
                    TextSpan(
                      text: ' $unit',
                      style: ProfileTypography.label(context),
                    ),
                ],
              ),
              style: ProfileTypography.result(context),
            ),
          ),
        ],
      ),
    ],
  );
}
