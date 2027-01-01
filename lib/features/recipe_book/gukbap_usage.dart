import 'package:flutter/material.dart';

import '../../domain/gukbap_lab.dart';
import '../../visual/visual.dart';
import 'recipe_book_item_info.dart';

/// The same eligibility and EXP line on recipe cards, details and craft steps.
/// Keep the numeric amount together when a compact card needs a second line.
class GukbapUsage extends StatelessWidget {
  const GukbapUsage({required this.meal, required this.style, super.key});

  final GukbapMeal meal;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '${meal.fitnessLevel}. Eating gives ${meal.fitnessExperience}. '
        '${meal.benefit}. ${meal.sharedCooldown}',
    excludeSemantics: true,
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 2,
      children: [
        Text(
          meal.fitnessLevel,
          style: style.copyWith(
            color: context.visualTheme.palette.text,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          meal.fitnessExperience,
          style: style.copyWith(
            color: ItemDetailStyle.accent(context.visualTheme),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
