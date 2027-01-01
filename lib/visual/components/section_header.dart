import 'package:bdo_craft_planner_flutter/visual/water/water_themes.dart';
import 'package:flutter/material.dart';

import '../foundations/theme_spec.dart';
import '../illuminated_ledger/ledger_ornament_painters.dart';
import '../sakura_night_garden/sakura_botanical_assets.dart';
import '../sakura_night_garden/sakura_motion.dart';
import 'section_header_flow.dart';

/// Theme-aware section title with a restrained retained-system divider.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.titleFontSize,
    this.spec,
    this.meta,
    this.leading,
    this.trailing,
    this.padding = EdgeInsets.zero,
    this.prioritizeTitle = false,
    this.animatedRule,
    this.titleBuilder,
    super.key,
  });

  final String title;
  final double? titleFontSize;
  final ThemeSpec? spec;
  final String? meta;
  final Widget? leading;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final bool prioritizeTitle;
  final SakuraLayer? animatedRule;
  final Widget Function(Widget label)? titleBuilder;

  static const Key titleKey = ValueKey<String>('section-header-title');
  static const Key ruleKey = ValueKey<String>('section-header-rule');
  static const Key coreKey = ValueKey<String>('section-header-core');
  static const Key trailingKey = ValueKey<String>('section-header-trailing');

  @override
  Widget build(BuildContext context) {
    final tokens = spec ?? context.visualTheme;
    final manuscript = tokens.family == RetainedVisualFamily.illuminatedLedger;
    final illustrated = tokens.isIllustrated;
    final sectionFontSize =
        titleFontSize ??
        (manuscript || illustrated
            ? (tokens.typography.section.fontSize ?? 25)
            : 28.0);
    final textScale =
        MediaQuery.textScalerOf(context).scale(sectionFontSize) /
        sectionFontSize;
    final enlargedText = textScale > 1.25;

    Text titleText() {
      final label = Text(
        title,
        key: titleKey,
        // Avalonia's Ledger TextBlock is a single no-wrap row. Retain a second
        // line only for the enlarged-text responsive layout.
        maxLines: prioritizeTitle
            ? null
            : tokens.usesDenseSplitLayout && !enlargedText
            ? 1
            : 2,
        overflow: prioritizeTitle ? TextOverflow.clip : TextOverflow.ellipsis,
        style:
            (switch (tokens.family) {
                  RetainedVisualFamily.illuminatedLedger =>
                    tokens.typography.section.copyWith(
                      color: tokens.palette.primary,
                    ),
                  RetainedVisualFamily.sakuraNightGarden ||
                  RetainedVisualFamily.water =>
                    tokens.typography.section.copyWith(
                      color: tokens.palette.text,
                      fontFamily: 'Georgia',
                      fontWeight: FontWeight.w600,
                    ),
                  RetainedVisualFamily.standard =>
                    tokens.typography.section.copyWith(
                      color: const Color(0xFFFFF1BB),
                      fontFamily: 'Georgia',
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      height: 1.08,
                    ),
                })
                .copyWith(
                  fontSize: titleFontSize,
                  shadows: tokens.brightness == Brightness.dark
                      ? [
                          Shadow(
                            color: tokens.palette.canvasDeep.withAlpha(174),
                            blurRadius: 5,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                )
                .smallCapsHeading,
      );
      return label;
    }

    Widget titleLabel() => titleBuilder?.call(titleText()) ?? titleText();

    ConstrainedBox metaLabel(String value) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.end,
        style: switch (tokens.family) {
          RetainedVisualFamily.illuminatedLedger =>
            tokens.typography.meta.copyWith(
              color: tokens.palette.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontStyle: FontStyle.normal,
            ),
          RetainedVisualFamily.sakuraNightGarden ||
          RetainedVisualFamily.water => tokens.typography.meta.copyWith(
            color: tokens.palette.textMuted,
            fontFamily: 'Segoe UI',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            fontStyle: FontStyle.normal,
          ),
          RetainedVisualFamily.standard => tokens.typography.meta.copyWith(
            color: const Color(0xFFAEEEDF),
            fontFamily: 'Segoe UI',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            fontStyle: FontStyle.normal,
          ),
        },
      ),
    );

    final inlineTrailing = prioritizeTitle ? null : trailing;

    final standardHeader =
        enlargedText && (meta != null || inlineTrailing != null)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (leading case final widget?) ...<Widget>[
                    widget,
                    const SizedBox(width: 9),
                  ],
                  Expanded(child: titleLabel()),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: <Widget>[
                    if (meta case final value?) metaLabel(value),
                    ?inlineTrailing,
                  ],
                ),
              ),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (leading case final widget?) ...<Widget>[
                widget,
                const SizedBox(width: 9),
              ],
              Expanded(child: titleLabel()),
              if (meta case final value?) ...<Widget>[
                const SizedBox(width: 12),
                metaLabel(value),
              ],
              if (inlineTrailing case final widget?) ...<Widget>[
                const SizedBox(width: 12),
                widget,
              ],
            ],
          );

    Widget ledgerTitleAndMeta() => enlargedText && meta != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (leading case final widget?) ...<Widget>[
                    widget,
                    const SizedBox(width: 9),
                  ],
                  Expanded(child: titleLabel()),
                ],
              ),
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: metaLabel(meta!)),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (leading case final widget?) ...<Widget>[
                widget,
                const SizedBox(width: 9),
              ],
              Expanded(child: titleLabel()),
              if (meta case final value?) ...<Widget>[
                const SizedBox(width: 12),
                metaLabel(value),
              ],
            ],
          );

    final ledgerCore = ConstrainedBox(
      key: coreKey,
      constraints: const BoxConstraints(minHeight: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ledgerTitleAndMeta(),
          const SizedBox(height: 2),
          SizedBox(
            key: ruleKey,
            height: 7,
            child: CustomPaint(
              painter: LedgerSectionRulePainter(
                trim: tokens.palette.trim.withAlpha(170),
              ),
            ),
          ),
        ],
      ),
    );

    final ledgerHeader = inlineTrailing == null
        ? ledgerCore
        : enlargedText
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ledgerCore,
              const SizedBox(height: 10),
              Align(
                key: trailingKey,
                alignment: Alignment.centerRight,
                child: inlineTrailing,
              ),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(child: ledgerCore),
              const SizedBox(width: 10),
              KeyedSubtree(key: trailingKey, child: inlineTrailing),
            ],
          );

    final illustratedRule = SizedBox(
      key: ruleKey,
      height: tokens.isWater ? 27 : 18,
      child: tokens.isWater
          ? WaterOrnament(
              tokens,
              title == 'Need First' ? 'right' : 'line',
              height: 27,
            )
          : animatedRule == null
          ? const SakuraSectionRuleAsset()
          : SakuraDecoration(
              animatedRule!,
              child: const SakuraSectionRuleAsset(),
            ),
    );
    final prioritizedIllustratedTitle = LayoutBuilder(
      builder: (context, constraints) {
        final label = titleLabel();
        final measure = TextPainter(
          text: TextSpan(text: title, style: titleText().style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final titleWidth = measure.width.ceilToDouble() + 1;
        measure.dispose();
        // Give real text priority; the ornament uses only genuine spare room.
        if (constraints.maxWidth < titleWidth + 24) return label;
        return Row(
          children: [
            SizedBox(width: titleWidth, child: label),
            const SizedBox(width: 10),
            Expanded(child: illustratedRule),
          ],
        );
      },
    );
    final illustratedHeader = ConstrainedBox(
      key: coreKey,
      constraints: const BoxConstraints(minHeight: 36),
      child: enlargedText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (leading case final widget?) ...<Widget>[
                      widget,
                      const SizedBox(width: 9),
                    ],
                    Expanded(child: titleLabel()),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(child: illustratedRule),
                    if (meta case final value?) ...<Widget>[
                      const SizedBox(width: 12),
                      metaLabel(value),
                    ],
                  ],
                ),
                if (inlineTrailing case final widget?) ...<Widget>[
                  const SizedBox(height: 6),
                  Align(
                    key: trailingKey,
                    alignment: Alignment.centerRight,
                    child: widget,
                  ),
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (leading case final widget?) ...<Widget>[
                  widget,
                  const SizedBox(width: 9),
                ],
                // Preserve the full canonical "Craft Queue" lockup at the
                // 1500px acceptance size. The previous 3:5 split made the
                // decorative branch win a few pixels over the real heading,
                // causing a visible ellipsis even though the row had room.
                if (prioritizeTitle)
                  Expanded(child: prioritizedIllustratedTitle)
                else ...[
                  Flexible(flex: 4, fit: FlexFit.loose, child: titleLabel()),
                  const SizedBox(width: 10),
                  Expanded(flex: 5, child: illustratedRule),
                ],
                if (meta case final value?) ...<Widget>[
                  const SizedBox(width: 12),
                  metaLabel(value),
                ],
                if (inlineTrailing case final widget?) ...<Widget>[
                  const SizedBox(width: 12),
                  KeyedSubtree(key: trailingKey, child: widget),
                ],
              ],
            ),
    );

    Widget header = switch (tokens.family) {
      RetainedVisualFamily.illuminatedLedger => ledgerHeader,
      RetainedVisualFamily.sakuraNightGarden ||
      RetainedVisualFamily.water => illustratedHeader,
      RetainedVisualFamily.standard => standardHeader,
    };
    if (prioritizeTitle && trailing != null) {
      double widthOf(String text, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble() + 1;
        painter.dispose();
        return width;
      }

      final minimumTitleWidth =
          widthOf(title, titleText().style!) +
          (meta == null
              ? 0
              : 12 +
                    widthOf(
                      meta!,
                      (metaLabel(meta!).child! as Text).style!,
                    ).clamp(0, 220));
      header = SectionHeaderFlow(
        minimumTitleWidth: minimumTitleWidth,
        forceStack: enlargedText,
        direction: Directionality.of(context),
        horizontalGap: manuscript ? 10 : 12,
        verticalGap: manuscript && enlargedText ? 10 : 6,
        title: header,
        actions: KeyedSubtree(key: trailingKey, child: trailing!),
      );
    }

    return Semantics(
      header: true,
      child: Padding(padding: padding, child: header),
    );
  }
}
