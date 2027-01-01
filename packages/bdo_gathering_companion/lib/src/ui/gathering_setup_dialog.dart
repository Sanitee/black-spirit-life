import 'package:bdo_number_input/bdo_number_input.dart';
import 'package:bdo_number_format/bdo_number_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/bairog_calculator.dart';
import '../domain/models.dart';
import 'buff_picker.dart';
import 'gathering_stone_stat_review.dart';
import 'theme.dart';

const gatheringEstimatePreferenceKey = 'gatheringEstimateSetup';

/// The same stats/options editor as the quick dialog, with immediate changes.
/// Unconfirmed example values are hints, never implicitly entered user stats.
class GatheringInlineStats extends StatelessWidget {
  const GatheringInlineStats({
    super.key,
    required this.catalog,
    required this.baseSettings,
    required this.effectiveSettings,
    required this.statsConfirmed,
    required this.onStatsChanged,
    required this.onStatsValidityChanged,
    this.enabled = true,
    this.contextId,
    this.advancedRequest = 0,
    this.onAdvancedExpandedChanged,
  });

  final Catalog catalog;
  final BairogCalculatorSettings baseSettings, effectiveSettings;
  final bool statsConfirmed, enabled;
  final void Function(BairogCalculatorSettings, bool) onStatsChanged;
  final ValueChanged<bool> onStatsValidityChanged;
  final Object? contextId;
  final int advancedRequest;
  final ValueChanged<bool>? onAdvancedExpandedChanged;

  @override
  Widget build(BuildContext context) => _GatheringSetupDialog(
    catalog: catalog,
    initial: baseSettings,
    inline: true,
    effectiveSettings: effectiveSettings,
    statsConfirmed: statsConfirmed,
    onStatsChanged: onStatsChanged,
    onStatsValidityChanged: onStatsValidityChanged,
    enabled: enabled,
    contextId: contextId,
    advancedRequest: advancedRequest,
    onAdvancedExpandedChanged: onAdvancedExpandedChanged,
  );
}

Future<BairogCalculatorSettings?> showGatheringSetupDialog({
  required BuildContext context,
  required Catalog catalog,
  required BairogCalculatorSettings initial,
  ValueChanged<BairogCalculatorSettings>? onPreview,
  bool statsConfirmed = true,
  double selectedDropBonus = 0,
  String preparationLabel = 'Prepare',
  bool requiresStoneStatReview = false,
}) => showDialog<BairogCalculatorSettings>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _GatheringSetupDialog(
    catalog: catalog,
    initial: initial,
    onPreview: onPreview,
    statsConfirmed: statsConfirmed,
    selectedDropBonus: selectedDropBonus,
    preparationLabel: preparationLabel,
    requiresStoneStatReview: requiresStoneStatReview,
  ),
);

class _GatheringSetupDialog extends StatefulWidget {
  const _GatheringSetupDialog({
    required this.catalog,
    required this.initial,
    this.onPreview,
    this.selectedDropBonus = 0,
    this.inline = false,
    this.effectiveSettings,
    this.statsConfirmed = true,
    this.onStatsChanged,
    this.onStatsValidityChanged,
    this.enabled = true,
    this.contextId,
    this.advancedRequest = 0,
    this.onAdvancedExpandedChanged,
    this.preparationLabel = 'Prepare',
    this.requiresStoneStatReview = false,
  });

  final Catalog catalog;
  final BairogCalculatorSettings initial;
  final ValueChanged<BairogCalculatorSettings>? onPreview;
  final bool inline, statsConfirmed, enabled;
  final BairogCalculatorSettings? effectiveSettings;
  final void Function(BairogCalculatorSettings, bool)? onStatsChanged;
  final ValueChanged<bool>? onStatsValidityChanged;
  final Object? contextId;
  final int advancedRequest;
  final ValueChanged<bool>? onAdvancedExpandedChanged;
  final String preparationLabel;
  final double selectedDropBonus;
  final bool requiresStoneStatReview;

  @override
  State<_GatheringSetupDialog> createState() => _GatheringSetupDialogState();
}

class _GatheringSetupDialogState extends State<_GatheringSetupDialog> {
  late final TextEditingController _mastery;
  late final TextEditingController _energy;
  late final TextEditingController _energyRecovery;
  late GatheringTool _selectedTool;
  BairogCalculatorSettings? _savedTool;
  late BairogMinigameMode _minigame;
  late BairogHedgehogTier _hedgehog;
  late bool _agris;
  late bool _bookOfMargahanCompleted;
  late bool _afuaru;
  late bool _chest;
  late bool _chestX10;
  late bool _fever;
  late bool _evergreenShard;
  late bool _afterTax;
  late Set<int> _expenses;
  String? _validationMessage;
  final _advanced = ExpansibleController();
  final _advancedKey = GlobalKey();
  bool _masteryEntered = false;
  bool _lastValidity = true;
  BairogCalculatorSettings? _lastEmitted;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _readTool(initial);
    _mastery = TextEditingController(
      text: !widget.statsConfirmed ? '' : _plainNumber(initial.mastery),
    );
    _energy = TextEditingController(text: _plainNumber(initial.yourEnergy));
    _energyRecovery = TextEditingController(
      text: _plainNumber(initial.naturalEnergyRecoveryPerThreeMinutes),
    );
    _syncOptions(initial);
  }

  void _syncOptions(BairogCalculatorSettings initial) {
    _minigame = initial.minigameMode;
    _hedgehog = initial.hedgehogTier;
    _agris = initial.agrisEnabled;
    _bookOfMargahanCompleted = initial.bookOfMargahanCompleted;
    _afuaru = initial.includeAfuaru;
    _chest = initial.includeChest;
    _chestX10 = initial.includeChestX10;
    _fever = initial.includeFeverTime;
    _evergreenShard = initial.includeEvergreenShard;
    _afterTax = initial.showTaxed;
    _expenses = Set<int>.from(initial.enabledExpenseItemIds);
  }

  @override
  void didUpdateWidget(_GatheringSetupDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.inline) return;
    if (oldWidget.contextId != widget.contextId ||
        (oldWidget.statsConfirmed && !widget.statsConfirmed)) {
      _resetFields();
      _reportValidityAfterBuild();
    } else {
      final before = oldWidget.initial;
      final next = widget.initial;
      final confirmedExternally =
          !oldWidget.statsConfirmed &&
          widget.statsConfirmed &&
          !_masteryEntered;
      void sync(
        TextEditingController controller,
        num oldValue,
        num newValue,
        num? echoedValue, {
        bool force = false,
      }) {
        if (!widget.statsConfirmed &&
            controller == _mastery &&
            !_masteryEntered) {
          return;
        }
        if (force || (oldValue != newValue && newValue != echoedValue)) {
          controller.text = _plainNumber(newValue);
        }
      }

      sync(
        _mastery,
        before.mastery,
        next.mastery,
        _lastEmitted?.mastery,
        force: confirmedExternally,
      );
      if ((before.tool != next.tool ||
              before.gatheringDropRatePercent !=
                  next.gatheringDropRatePercent) &&
          (_tool != next.tool || _baseRate != next.gatheringDropRatePercent)) {
        _readTool(next);
      }
      sync(
        _energy,
        before.yourEnergy,
        next.yourEnergy,
        _lastEmitted?.yourEnergy,
      );
      sync(
        _energyRecovery,
        before.naturalEnergyRecoveryPerThreeMinutes,
        next.naturalEnergyRecoveryPerThreeMinutes,
        _lastEmitted?.naturalEnergyRecoveryPerThreeMinutes,
      );
      if (!before.hasSameValuesAs(next)) {
        _syncOptions(next);
        _lastEmitted = null;
      }
      _reportValidityAfterBuild();
    }
    if (oldWidget.advancedRequest != widget.advancedRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _advanced.expand();
        final target = _advancedKey.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
    }
  }

  void _resetFields() {
    final initial = widget.initial;
    _readTool(initial);
    _mastery.text = widget.statsConfirmed ? _plainNumber(initial.mastery) : '';
    _energy.text = _plainNumber(initial.yourEnergy);
    _energyRecovery.text = _plainNumber(
      initial.naturalEnergyRecoveryPerThreeMinutes,
    );
    _masteryEntered = false;
    _lastEmitted = null;
    _syncOptions(initial);
  }

  bool get _masteryIsOptional =>
      widget.inline &&
      !widget.statsConfirmed &&
      !_masteryEntered &&
      _mastery.text.isEmpty;

  void _reportValidityAfterBuild() {
    final valid = _validDraft != null;
    if (_lastValidity == valid) return;
    _lastValidity = valid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastValidity == valid) {
        widget.onStatsValidityChanged?.call(valid);
      }
    });
  }

  @override
  void dispose() {
    _mastery.dispose();
    _energy.dispose();
    _energyRecovery.dispose();
    _advanced.dispose();
    super.dispose();
  }

  void _numberChanged(TextEditingController controller) {
    if (!mounted) return;
    setState(() {
      _validationMessage = null;
      if (controller == _mastery) _masteryEntered = true;
    });
    _previewDraft();
  }

  void _updateDraft(VoidCallback update) {
    setState(() {
      update();
      _validationMessage = null;
    });
    _previewDraft();
  }

  void _previewDraft() {
    final draft = _validDraft;
    if (!widget.inline) {
      if (draft != null) widget.onPreview?.call(draft);
      return;
    }
    final valid = draft != null;
    _lastValidity = valid;
    widget.onStatsValidityChanged?.call(valid);
    if (draft != null) {
      _lastEmitted = draft;
      widget.onStatsChanged?.call(
        draft,
        widget.statsConfirmed || _masteryEntered,
      );
    }
  }

  // Older profiles can contain an exact manual total or a tool plus extra gear.
  // Keep that reading until the player explicitly chooses a tool preset.
  void _readTool(BairogCalculatorSettings settings) {
    final custom =
        settings.tool == GatheringTool.manual ||
        settings.gatheringDropRatePercent != settings.tool.bonus;
    _savedTool = custom ? settings : null;
    _selectedTool = custom ? GatheringTool.manual : settings.tool;
  }

  GatheringTool get _tool =>
      _selectedTool == GatheringTool.manual ? _savedTool!.tool : _selectedTool;
  double get _baseRate => _selectedTool == GatheringTool.manual
      ? _savedTool!.gatheringDropRatePercent
      : _selectedTool.bonus.toDouble();

  void _selectTool(GatheringTool next) {
    if (next != _selectedTool) _updateDraft(() => _selectedTool = next);
  }

  BairogCalculatorSettings? get _validDraft {
    final mastery = _masteryIsOptional
        ? widget.initial.mastery
        : parseWholeQuantity(_mastery.text.trim());
    final energy = _double(_energy.text);
    final recovery = _double(_energyRecovery.text);
    if (mastery == null ||
        mastery < 0 ||
        mastery > 3000 ||
        energy == null ||
        energy < 0 ||
        recovery == null ||
        recovery < 0) {
      return null;
    }
    return widget.initial.copyWith(
      mastery: mastery,
      gatheringDropRatePercent: _baseRate,
      tool: _tool,
      minigameMode: _minigame,
      hedgehogTier: _hedgehog,
      agrisEnabled: _agris,
      bookOfMargahanCompleted: _bookOfMargahanCompleted,
      enabledExpenseItemIds: Set<int>.unmodifiable(_expenses),
      yourEnergy: energy,
      naturalEnergyRecoveryPerThreeMinutes: recovery,
      includeAfuaru: _afuaru,
      includeChest: _chest,
      includeChestX10: _chestX10,
      includeFeverTime: _fever,
      includeEvergreenShard: _evergreenShard,
      showTaxed: _afterTax,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inline) return _inlineEditor();
    final viewport = MediaQuery.sizeOf(context);
    final maxHeight = (viewport.height - 32).clamp(0.0, 900.0);
    return Dialog(
      key: const ValueKey('gathering-setup-dialog'),
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        key: const ValueKey('gathering-setup-frame'),
        constraints: BoxConstraints(maxWidth: 720, maxHeight: maxHeight),
        child: GlassSurface(
          elevated: true,
          reading: true,
          radius: 18,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dialogHeader(),
              Divider(height: 1, color: context.glass.strongLine),
              Flexible(
                child: SingleChildScrollView(
                  key: const ValueKey('gathering-setup-scroll'),
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
                  child: Column(
                    key: const ValueKey('gathering-setup-single-column'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _setupSection(),
                      const SizedBox(height: 18),
                      _advancedOptions(),
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: context.glass.strongLine),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_validationMessage case final message?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Text(
                          message,
                          style: TextStyle(
                            color: context.gatheringColors.danger,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          key: const ValueKey('apply-gathering-setup'),
                          onPressed: _apply,
                          child: const Text('Save stats'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inlineEditor() => Column(
    key: const ValueKey('inline-stats-editor'),
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              'Your stats',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontSize: 21),
            ),
          ),
          GatheringQuietIconButton(
            key: const ValueKey('inline-stats-info'),
            tooltip: 'About base stats',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Base stats'),
                scrollable: true,
                content: const Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Use your Gathering Mastery with your tool equipped.'),
                    SizedBox(height: 10),
                    Text(
                      'Prepare adds the selected tool’s drop bonus and your selected buffs automatically.',
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            icon: Icon(
              Icons.info_outline,
              size: 17,
              color: context.gatheringColors.muted,
            ),
          ),
          if (_validDraft == null)
            GatheringQuietIconButton(
              key: const ValueKey('inline-stats-reset'),
              tooltip: 'Discard unfinished stat changes',
              onPressed: widget.enabled
                  ? () {
                      setState(_resetFields);
                      _lastValidity = true;
                      widget.onStatsValidityChanged?.call(true);
                    }
                  : null,
              icon: const Icon(Icons.undo, size: 18),
            ),
        ],
      ),
      const SizedBox(height: 4),
      _setupSection(),
      if (widget.statsConfirmed && _validDraft != null) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'With selected buffs',
              style: TextStyle(
                fontSize: 13,
                color: context.gatheringColors.muted,
              ),
            ),
            ValueChangePulse(
              value: widget.effectiveSettings!.mastery,
              child: Text(
                '${countText(widget.effectiveSettings!.mastery)} Mastery',
                key: const ValueKey('preparation-effective-mastery'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  color: context.gatheringColors.accent,
                ),
              ),
            ),
            ValueChangePulse(
              value: widget.effectiveSettings!.gatheringDropRatePercent,
              child: Text(
                '${numberText(widget.effectiveSettings!.gatheringDropRatePercent)}% Drop rate',
                key: const ValueKey('preparation-effective-drop-rate'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  color: context.gatheringColors.accent,
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 6),
      _advancedOptions(),
    ],
  );

  Widget _dialogHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 18, 16, 16),
    child: Row(
      children: [
        const GameIcon('assets/icons/items/735353.webp', size: 42, grade: 3),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Your stats',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        GatheringQuietIconButton(
          onPressed: () => Navigator.pop(context),
          tooltip: 'Close',
          icon: const Icon(Icons.close, size: 21),
        ),
      ],
    ),
  );

  Widget _setupSection() => Column(
    key: const ValueKey('gathering-setup-inputs'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.requiresStoneStatReview)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: GatheringStoneStatReview(),
        ),
      _fieldLabel('Gathering tool'),
      const SizedBox(height: 6),
      Wrap(
        key: const ValueKey('gathering-tool-picker'),
        spacing: 4,
        runSpacing: 4,
        children: [
          _toolIcon(GatheringTool.basic),
          for (final tool in GatheringTool.values)
            if (tool != GatheringTool.basic &&
                (tool != GatheringTool.manual || _savedTool != null))
              _toolIcon(tool),
        ],
      ),
      const SizedBox(height: 16),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          width: MediaQuery.textScalerOf(context).scale(112),
          child: _numberField(
            key: widget.inline
                ? 'inline-stats-mastery'
                : 'gathering-setup-mastery',
            controller: _mastery,
            label: 'Mastery',
            hint: '0–3.000',
            integer: true,
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'With your tool equipped, copy your mastery from P → Life Skill → Gathering before using buffs.',
        key: const ValueKey('gathering-base-stats-note'),
        style: TextStyle(color: context.gatheringColors.muted),
      ),
      if (_selectedTool == GatheringTool.manual)
        Text(
          'Saved drop bonus ${_plainNumber(_baseRate)}%',
          key: const ValueKey('saved-drop-bonus'),
          style: TextStyle(color: context.gatheringColors.muted),
        ),
      if (_tool.fixedChance)
        const Text(
          'This tool sets the drop chance. Quantities use a base-yield estimate.',
        ),
      if (!widget.inline)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _fieldLabel('Drop bonus'),
              Text(
                '${_plainNumber(_baseRate + widget.selectedDropBonus)}%',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: context.gatheringColors.accent,
                ),
              ),
              if (widget.selectedDropBonus != 0)
                Text(
                  'including ${numberText(widget.selectedDropBonus)}% from ${widget.preparationLabel}',
                ),
            ],
          ),
        ),
    ],
  );

  Widget _toolIcon(GatheringTool tool) {
    final (label, art, grade) = switch (tool) {
      GatheringTool.basic => ('Basic', 'hoe', 0),
      GatheringTool.manos => ('Manos', 'manos_hoe', 4),
      GatheringTool.dostter => ('Dostter', 'steel_hoe', 2),
      GatheringTool.loggia => ('Loggia', 'steel_hoe', 1),
      GatheringTool.leight => ('Leight', 'steel_hoe', 3),
      GatheringTool.stella => ('Stella', 'stella_hoe', 3),
      GatheringTool.magic => ('Magic', 'magic_hoe', 3),
      GatheringTool.demihar => ('Demihar', 'magic_hoe', 3),
      GatheringTool.manual => ('Saved', '', 0),
    };
    final selected = _selectedTool == tool;
    final colors = context.gatheringColors;
    final description = tool == GatheringTool.manual
        ? '${_savedTool!.tool.label} · ${_plainNumber(_savedTool!.gatheringDropRatePercent)}% saved bonus'
        : '$label · +${tool.bonus}% gathering drop rate';
    return Semantics(
      button: true,
      selected: selected,
      enabled: widget.enabled,
      label: description,
      child: Tooltip(
        message: description,
        excludeFromSemantics: true,
        child: InkWell(
          key: ValueKey('gathering-tool-${tool.name}'),
          borderRadius: BorderRadius.circular(8),
          onTap: widget.enabled ? () => _selectTool(tool) : null,
          child: ExcludeSemantics(
            child: Container(
              constraints: BoxConstraints(
                minWidth: MediaQuery.textScalerOf(context).scale(54),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: selected ? context.glass.accentSelectionSoft : null,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected ? colors.accent : Colors.transparent,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (art.isNotEmpty)
                    GameIcon(
                      'assets/icons/tools/$art.webp',
                      size: 36,
                      grade: grade,
                    )
                  else
                    SizedBox.square(
                      dimension: 36,
                      child: Icon(Icons.tune, color: colors.muted),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? colors.ink : colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _advancedOptions() => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: KeyedSubtree(
      key: _advancedKey,
      child: ExpansionTile(
        key: ValueKey(
          widget.inline ? 'inline-stats-advanced' : 'gathering-stats-advanced',
        ),
        controller: _advanced,
        expansionAnimationStyle: AnimationStyle(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        ),
        onExpansionChanged: widget.onAdvancedExpandedChanged,
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 16, bottom: 10),
        title: Text(
          'Advanced options',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: 14.5,
            color: context.gatheringColors.muted,
          ),
        ),
        children: [
          Wrap(
            spacing: 24,
            runSpacing: 20,
            children: [
              _optionGroup('Gathering minigame', [
                _choice(
                  key: 'minigame-none',
                  label: 'Off',
                  selected: _minigame == BairogMinigameMode.none,
                  onTap: () =>
                      _updateDraft(() => _minigame = BairogMinigameMode.none),
                ),
                _choice(
                  key: 'minigame-normal',
                  label: 'Normal · 5%',
                  selected: _minigame == BairogMinigameMode.normal,
                  onTap: () =>
                      _updateDraft(() => _minigame = BairogMinigameMode.normal),
                ),
                _choice(
                  key: 'minigame-event',
                  label: 'Event · 10%',
                  selected: _minigame == BairogMinigameMode.event,
                  onTap: () =>
                      _updateDraft(() => _minigame = BairogMinigameMode.event),
                ),
              ]),
              _optionGroup('Extra-gather pet tier', [
                for (final tier in BairogHedgehogTier.values)
                  _choice(
                    key: 'hedgehog-${tier.storageValue}',
                    label: tier == BairogHedgehogTier.none
                        ? 'None'
                        : 'T${tier.storageValue}',
                    selected: _hedgehog == tier,
                    onTap: () => _updateDraft(() => _hedgehog = tier),
                  ),
              ]),
            ],
          ),
          const SizedBox(height: 24),
          _lootOptionsSection(),
          const SizedBox(height: 24),
          _energyRecoverySection(),
        ],
      ),
    ),
  );

  Widget _lootOptionsSection() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _sectionHeader('LOOT OPTIONS'),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          SizedBox(
            // Keep the two rates together when they wrap at larger text sizes.
            width: _agris ? double.infinity : null,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _toggle(
                  key: 'agris',
                  label: 'Agris',
                  help:
                      'Uses Agris Fever points for +200% base loot on eligible '
                      'materials, or +300% after completing the Book of Margahan.',
                  selected: _agris,
                  assign: (value) => _agris = value,
                ),
                if (_agris)
                  for (final completed in [false, true])
                    Semantics(
                      button: true,
                      inMutuallyExclusiveGroup: true,
                      selected: _bookOfMargahanCompleted == completed,
                      child: _choice(
                        key: completed ? 'agris-book' : 'agris-normal',
                        label: completed
                            ? 'Book of Margahan +300%'
                            : 'Normal +200%',
                        selected: _bookOfMargahanCompleted == completed,
                        onTap: () => _updateDraft(
                          () => _bookOfMargahanCompleted = completed,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          _toggle(
            key: 'afuaru',
            label: 'Afuaru',
            help:
                'Rare goblin that can appear while lumbering or gathering sap. Adds his average loot.',
            selected: _afuaru,
            assign: (value) => _afuaru = value,
          ),
          _toggle(
            key: 'treasure-chests',
            label: 'Treasure chests',
            help:
                'Buried Trace chests found while gathering. Adds average rewards and deducts one Gold Key per chest.',
            selected: _chest,
            assign: (value) => _chest = value,
          ),
          _toggle(
            key: 'minigame-chest',
            label: '10× minigame chest',
            help:
                'Adds the average value of rare chest procs during 10× minigames. They are not guaranteed.',
            selected: _chestX10,
            assign: (value) => _chestX10 = value,
          ),
          _toggle(
            key: 'fever-time',
            label: 'Fever Time',
            help:
                'Automatic weekend gathering bonus. You don\'t activate it yourself. Turn this on during Fever Time to include the extra Sharp Shard chance.',
            selected: _fever,
            assign: (value) => _fever = value,
          ),
          _toggle(
            key: 'evergreen-shard',
            label: 'Evergreen Shard',
            help:
                'Rare gathering drop that replaced the old WON Life EXP Crystal. Adds its average value.',
            selected: _evergreenShard,
            assign: (value) => _evergreenShard = value,
          ),
          _toggle(
            key: 'marketplace-tax',
            label: 'After Marketplace tax',
            help: 'Uses the 84.5% Central Market payout.',
            selected: _afterTax,
            assign: (value) => _afterTax = value,
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Rare drops use long-term averages. Your actual hour can be higher or lower.',
        key: ValueKey('loot-options-average-note'),
        style: TextStyle(
          fontSize: 12.5,
          color: context.gatheringColors.muted,
          height: 1.4,
        ),
      ),
    ],
  );

  Widget _energyRecoverySection() => Column(
    key: const ValueKey('gathering-setup-energy-recovery-section'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _sectionHeader('ENERGY RECOVERY'),
      const SizedBox(height: 10),
      Text(
        'Estimated for Gathering Professional 3+. Enter your recovery without '
        'the medicines below; include other active buffs.',
        style: TextStyle(
          fontSize: 13,
          color: context.gatheringColors.muted,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      _compactFields(
        children: [
          _numberField(
            key: 'gathering-setup-energy',
            controller: _energy,
            label: 'Starting Energy',
            hint: '500',
          ),
          _numberField(
            key: 'gathering-setup-energy-recovery',
            controller: _energyRecovery,
            label: 'Recovery / 3 min',
            hint: '3',
          ),
        ],
      ),
      const SizedBox(height: 14),
      _compactTiles(
        key: const ValueKey('gathering-setup-energy-expenses-grid'),
        children: [
          for (final expense in bairogEnergyExpenses) _expenseToggle(expense),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Assumes refills are ready and fully used; tick timing and wasted '
        'Energy are not modeled. Miraculous: one dose, 1-hour buff, '
        '22-hour cooldown. Costs/h include that dose in the first hour.',
        key: const ValueKey('gathering-energy-estimate-assumptions'),
        style: TextStyle(
          fontSize: 12.5,
          color: context.gatheringColors.muted,
          height: 1.4,
        ),
      ),
    ],
  );

  Widget _sectionHeader(String label) => Row(
    children: [
      Flexible(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
            color: context.gatheringColors.accent,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Divider(height: 1, color: context.glass.insetLine)),
    ],
  );

  Widget _compactFields({required List<Widget> children}) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final width = (245 * scale).clamp(0.0, constraints.maxWidth);
      return Wrap(
        spacing: 16,
        runSpacing: 18,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );

  Widget _optionGroup(String label, List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _fieldLabel(label),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: children),
    ],
  );

  Widget _compactTiles({Key? key, required List<Widget> children}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final twoColumns = constraints.maxWidth >= 680 * scale;
          const gap = 8.0;
          final width = twoColumns
              ? (constraints.maxWidth - gap) / 2
              : (540 * scale).clamp(0.0, constraints.maxWidth);
          return Wrap(
            key: key,
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children)
                SizedBox(width: width, child: child),
            ],
          );
        },
      );

  Widget _numberField({
    required String key,
    required TextEditingController controller,
    required String label,
    required String hint,
    bool integer = false,
  }) => TextField(
    key: ValueKey(key),
    controller: controller,
    enabled: widget.enabled,
    onChanged: (_) => _numberChanged(controller),
    keyboardType: TextInputType.numberWithOptions(decimal: !integer),
    inputFormatters: groupedNumberFormatters(
      widget.inline
          ? null
          : [FilteringTextInputFormatter.allow(RegExp(r'[0-9., ]'))],
    ),
    style: Theme.of(context).textTheme.titleMedium?.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.w600,
    ),
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: context.gatheringColors.muted,
      ),
      floatingLabelStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: context.gatheringColors.muted,
      ),
      hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: context.gatheringColors.muted,
      ),
      errorText: widget.inline ? _fieldError(controller) : null,
      errorMaxLines: 2,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    ),
  );

  Widget _fieldLabel(String label) => Text(
    label,
    style: TextStyle(
      fontSize: 14,
      color: context.gatheringColors.ink,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _choice({
    required String key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => GlassControl(
    key: ValueKey(key),
    selected: selected,
    radius: 10,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: widget.enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: context.gatheringColors.ink,
          ),
        ),
      ),
    ),
  );

  Widget _toggle({
    required String key,
    required String label,
    required String help,
    required bool selected,
    required ValueChanged<bool> assign,
  }) => Tooltip(
    message: help,
    waitDuration: const Duration(milliseconds: 350),
    excludeFromSemantics: true,
    child: Semantics(
      key: ValueKey('loot-option-semantics-$key'),
      hint: help,
      toggled: selected,
      child: GlassControl(
        selected: selected,
        radius: 8,
        child: FilterChip(
          key: ValueKey('loot-option-$key'),
          labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: context.gatheringColors.ink,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(label)),
              const SizedBox(width: 4),
              ExcludeSemantics(
                child: Icon(
                  Icons.info_outline,
                  size: 13,
                  color: context.gatheringColors.muted,
                ),
              ),
            ],
          ),
          selected: selected,
          color: const WidgetStatePropertyAll(Colors.transparent),
          showCheckmark: true,
          onSelected: widget.enabled
              ? (value) => _updateDraft(() => assign(value))
              : null,
          visualDensity: VisualDensity.compact,
          side: BorderSide.none,
        ),
      ),
    ),
  );

  Widget _expenseToggle(BairogEnergyExpense expense) {
    final selected = _expenses.contains(expense.bdoItemId);
    final buff = widget.catalog.buffs
        .where((entry) => entry.id == 'buff-${expense.bdoItemId}')
        .firstOrNull;
    final icon = buff?.icon ?? '';
    return GlassControl(
      selected: selected,
      radius: 9,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: widget.enabled
            ? () => _updateDraft(() {
                if (selected) {
                  _expenses.remove(expense.bdoItemId);
                } else {
                  _expenses.add(expense.bdoItemId);
                  if (expense.bdoItemId == 821144) _expenses.remove(821145);
                  if (expense.bdoItemId == 821145) _expenses.remove(821144);
                }
              })
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              GameIcon(icon, size: 36, grade: buff?.grade),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      expense.singleUsePerSession
                          ? '1 dose · 1 hour · 22-hour cooldown'
                          : expense.usesPerHour != null
                          ? '${_plainNumber(expense.usesPerHour!)} uses/hour'
                          : '${_plainNumber(expense.durationHours!)} hour duration',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: context.gatheringColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (buff != null)
                GatheringQuietIconButton(
                  key: ValueKey('energy-expense-info-${buff.id}'),
                  onPressed: () => showBuffInfo(context, widget.catalog, buff),
                  tooltip: 'About ${buff.name}',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  icon: Icon(
                    Icons.info_outline,
                    size: 17,
                    color: context.gatheringColors.muted,
                  ),
                ),
              Checkbox(
                value: selected,
                visualDensity: VisualDensity.compact,
                onChanged: widget.enabled
                    ? (value) => _updateDraft(() {
                        value == true
                            ? _expenses.add(expense.bdoItemId)
                            : _expenses.remove(expense.bdoItemId);
                      })
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _apply() {
    final mastery = parseWholeQuantity(_mastery.text.trim());
    final energy = _double(_energy.text);
    final recovery = _double(_energyRecovery.text);
    if (mastery == null || mastery < 0 || mastery > 3000) {
      setState(
        () => _validationMessage = 'Mastery must be between 0 and 3.000.',
      );
      return;
    }
    if (energy == null || energy < 0 || recovery == null || recovery < 0) {
      setState(
        () => _validationMessage = 'Energy values must be zero or higher.',
      );
      return;
    }
    Navigator.pop(context, _validDraft!);
  }

  String? _fieldError(TextEditingController controller) {
    if (_masteryIsOptional && controller == _mastery) {
      return null;
    }
    if (controller == _mastery) {
      final value = parseWholeQuantity(controller.text.trim());
      return value == null || value < 0 || value > 3000
          ? 'Enter a whole number from 0 to 3.000.'
          : null;
    }
    final value = _double(controller.text);
    return value == null || value < 0
        ? 'Enter zero or a positive number.'
        : null;
  }

  static double? _double(String value) {
    final parsed = parsePlannerNumber(value);
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  static String _plainNumber(num value) =>
      formatGroupedEditableQuantity(value.toDouble(), fractionDigits: 12);
}
