import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../domain/state/planner_state.dart';
import '../domain/state/sakura_motion_settings.dart';
import '../domain/state/water_motion_settings.dart';
import '../visual/foundations/theme_registry.dart';
import '../visual/foundations/theme_spec.dart';
import '../visual/illuminated_ledger/ledger_backdrop.dart';
import '../visual/sakura_night_garden/sakura_backdrop.dart';
import '../visual/sakura_night_garden/sakura_botanical_assets.dart';
import '../visual/sakura_night_garden/sakura_motion.dart';
import '../visual/sakura_night_garden/sakura_spec.dart';
import '../visual/standard/standard_backdrop.dart';
import '../visual/standard/standard_spec.dart';
import '../visual/water/water_motion.dart';
import '../visual/water/water_themes.dart';
import 'appearance/appearance_actions.dart';
import 'first_run_setup.dart';
import 'first_run_setup_view.dart';
import 'window/app_startup_frame.dart';
import 'workspace/application_workspace_presentation.dart';

/// The picker works on a draft. Only the setup's final Save writes the profile.
class TrialThemeChoice {
  const TrialThemeChoice(this.id, this.animate);
  final String id;
  final bool animate;

  PlannerState apply(PlannerState document) {
    final current = document.forMode(document.activeMode).appearance;
    final next = current.background == id
        ? document
        : AppearanceActions.selectSharedBackground(document, id);
    final theme = RetainedThemeRegistry.resolve(backgroundId: id);
    if (theme.isWater) {
      final motion = next.waterMotion.forTheme(id);
      return next.copyWith(
        waterMotion: next.waterMotion.withTheme(
          id,
          motion.copyWith(animated: animate, paused: false),
        ),
      );
    }
    if (theme.isSakuraNightGarden) {
      return next.copyWith(
        sakuraMotion: next.sakuraMotion.copyWith(
          animated: animate,
          paused: false,
        ),
      );
    }
    return next;
  }
}

class TrialWelcome extends StatefulWidget {
  const TrialWelcome({
    super.key,
    required this.document,
    required this.groups,
    required this.busy,
    required this.error,
    required this.onSkip,
    required this.onFinish,
    this.preview = false,
  });
  final PlannerState document;
  final List<FirstRunSetupGroup> groups;
  final bool busy;
  final Object? error;
  final VoidCallback onSkip;
  final bool preview;
  final void Function(FirstRunSetupAnswers, TrialThemeChoice) onFinish;
  @override
  State<TrialWelcome> createState() => _TrialWelcomeState();
}

class _TrialWelcomeState extends State<TrialWelcome>
    with TickerProviderStateMixin {
  static final _themes = [
    SakuraNightGardenSpec.theme,
    WaterThemes.koiRain,
    WaterThemes.blueBelow,
    WaterThemes.stillwater,
    RetainedThemeRegistry.illuminatedLedger,
    StandardSpec.theme,
  ];
  final _stage = GlobalKey();
  final _anchors = List.generate(_themes.length, (_) => GlobalKey());
  late final _sakura = ValueNotifier<SakuraMotionSettings>(
    widget.document.sakuraMotion,
  );
  late final _water = ValueNotifier<WaterMotionSettings>(
    widget.document.waterMotion,
  );
  late final _entry = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1060),
  );
  late final _page = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 630),
  );
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1080),
    value: 1,
  );
  late final _original = widget.document
      .forMode(widget.document.activeMode)
      .appearance;
  late String _id = _original.background;
  ThemeSpec get _theme => RetainedThemeRegistry.resolve(backgroundId: _id);
  late bool _animate = _theme.isWater
      ? _water.value.forTheme(_id).animated &&
            !_water.value.forTheme(_id).paused
      : _sakura.value.animated && !_sakura.value.paused;
  TrialThemeChoice get _choice => TrialThemeChoice(_id, _animate);
  bool _settings = false, _started = false, _reduced = false;
  Offset _origin = Offset.zero;
  ThemeSpec? _oldTheme;
  String? _oldId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _entry.value = _wave.value = 1;
      _page.value = _settings ? 1 : 0;
      _oldTheme = null;
    } else if (!_started) {
      _entry.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _entry.dispose();
    _page.dispose();
    _wave.dispose();
    _sakura.dispose();
    _water.dispose();
    super.dispose();
  }

  void _updateMotion() {
    final draft = _choice.apply(widget.document);
    _sakura.value = draft.sakuraMotion;
    _water.value = draft.waterMotion;
  }

  void _pick(int i) {
    final scene = _themes[i];
    final id = scene.isStandard
        ? (RetainedThemeRegistry.resolve(
                backgroundId: _original.background,
              ).isStandard
              ? _original.background
              : StandardSpec.defaultBackgroundId)
        : scene.id;
    final frame = _stage.currentContext?.findRenderObject() as RenderBox?;
    final anchor = _anchors[i].currentContext?.findRenderObject() as RenderBox?;
    if (frame != null && anchor != null) {
      _origin = anchor.localToGlobal(
        anchor.size.center(Offset.zero),
        ancestor: frame,
      );
    }
    setState(() {
      _oldTheme = id == _id || _reduced ? null : _theme;
      _oldId = _id;
      if (_id != id) _animate = true;
      _id = id;
      _updateMotion();
    });
    if (!_reduced) {
      _wave.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted && _wave.isCompleted && _oldTheme != null) {
          setState(() => _oldTheme = null);
        }
      });
    }
  }

  void _step(bool settings) {
    FocusScope.of(context).unfocus();
    setState(() => _settings = settings);
    if (_reduced) {
      _page.value = settings ? 1 : 0;
      return;
    }
    if (settings) {
      _page.forward();
    } else {
      _page.reverse();
    }
  }

  Widget _scene(ThemeSpec theme, String id, {bool live = true}) {
    return RepaintBoundary(
      key: ValueKey('scene-$id'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (theme.isWater)
            WaterScene(theme, active: live)
          else if (theme.isSakuraNightGarden) ...[
            const SakuraNightGardenBackdrop(sidebarRegionWidth: 0),
            const Positioned(
              left: 0,
              bottom: 0,
              width: 316,
              height: 464,
              child: SakuraDecoration(
                SakuraLayer.branch,
                child: FittedBox(child: SakuraSidebarBotanicalAsset()),
              ),
            ),
            const SakuraDecoration(SakuraLayer.petals),
          ] else if (theme.isIlluminatedLedger)
            const LedgerBackdrop(showCenterFold: false, showSidebarFold: false)
          else
            StandardBackdrop(backgroundId: id),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [
                  const Color(
                    0xff02040b,
                  ).withAlpha(theme.isIlluminatedLedger ? 165 : 58),
                  const Color(
                    0xff02040b,
                  ).withAlpha(theme.isIlluminatedLedger ? 215 : 144),
                ],
                radius: .86,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = _original.background == _id
        ? _original
        : AppearanceActions.applySceneDefaults(_original, _id);
    final presentation = ApplicationWorkspacePresentation.resolve(
      destination: ApplicationWorkspaceDestination.planner,
      appearance: appearance,
    );
    final spec = presentation.spec;
    final accent = _accent(spec);
    final activeScene = _scene(spec, _id);
    return ThemeSpecScope(
      spec: spec,
      child: StandardVisualScope(
        settings: presentation.standardSettings,
        child: Theme(
          data: spec.materialTheme(),
          child: WaterMotionScope(
            notifier: _water,
            child: SakuraMotionHost(
              active: spec.isSakuraNightGarden,
              settings: _sakura,
              child: AppStartupFrame(
                backgroundColor: spec.palette.canvasDeep,
                child: Stack(
                  key: _stage,
                  fit: StackFit.expand,
                  children: [
                    if (_oldTheme != null)
                      _scene(_oldTheme!, _oldId!, live: false),
                    ClipPath(
                      clipper: _SceneClip(_wave, _origin, _oldTheme != null),
                      child: activeScene,
                    ),
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _Waterline(
                            _wave,
                            _origin,
                            accent,
                            spec.isSakuraNightGarden,
                          ),
                        ),
                      ),
                    ),
                    _layer(false, _gallery(spec, accent)),
                    _layer(
                      true,
                      FirstRunSetupView(
                        document: widget.document,
                        groups: widget.groups,
                        preview: widget.preview,
                        busy: widget.busy,
                        error: widget.error,
                        onThemes: () => _step(false),
                        onSkip: widget.onSkip,
                        onFinish: (a) => widget.onFinish(a, _choice),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _layer(bool settings, Widget content) => AnimatedBuilder(
    animation: _page,
    child: IgnorePointer(
      ignoring: _settings != settings,
      child: ExcludeFocus(
        excluding: _settings != settings,
        child: RepaintBoundary(child: content),
      ),
    ),
    builder: (context, child) {
      final value = settings
          ? const Interval(
              .26,
              1,
              curve: Curves.easeOutCubic,
            ).transform(_page.value)
          : 1 -
                const Interval(
                  0,
                  .60,
                  curve: Curves.easeInOutCubic,
                ).transform(_page.value);
      return Offstage(
        offstage: value == 0,
        child: TickerMode(
          enabled: value > 0,
          child: Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, (1 - value) * (settings ? 38 : -24)),
              child: Transform.scale(
                scale: 1 - (1 - value) * (settings ? .045 : .025),
                child: child,
              ),
            ),
          ),
        ),
      );
    },
  );
  Color _accent(ThemeSpec s) => s.isIlluminatedLedger
      ? const Color(0xffffd994)
      : s.isStandard
      ? const Color(0xff9aefcd)
      : s.palette.primaryBright;
  Widget _arrive(double from, Widget child) => AnimatedBuilder(
    animation: _entry,
    child: child,
    builder: (context, child) {
      final t = Interval(
        from,
        math.min(1, from + .54),
        curve: Curves.easeOutCubic,
      ).transform(_entry.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 32),
          child: Transform.scale(scale: .96 + .04 * t, child: child),
        ),
      );
    },
  );

  Widget _gallery(ThemeSpec spec, Color accent) => LayoutBuilder(
    builder: (context, b) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final width = math.min(1240.0, b.maxWidth - 56);
      final cols = width >= 984 * scale
          ? 6
          : width >= 490 * scale
          ? 3
          : width >= 314 * scale
          ? 2
          : 1;
      const gap = 15.0;
      final w = math.min(232.0, (width - (cols - 1) * gap) / cols);
      final h = cols == 6
          ? (w * 1.72).clamp(240.0, 352.0)
          : (b.maxHeight * .31).clamp(184.0, 262.0);
      final compact = cols < 6 || b.maxHeight < 670;
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: b.maxHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _arrive(
                  0,
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'BLACK SPIRIT LIFE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          letterSpacing: 4.7,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Choose your theme',
                        textAlign: TextAlign.center,
                        style: SakuraNightGardenSpec.theme.typography.display
                            .copyWith(
                              fontSize: compact ? 32 : 42,
                              height: 1.13,
                              color: const Color(0xfffff6ec),
                              shadows: const [
                                Shadow(color: Colors.black, blurRadius: 16),
                              ],
                            ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 216,
                        height: 26,
                        child: spec.isWater
                            ? Image.asset(
                                'assets/water/${spec.id}-under.png',
                                fit: BoxFit.contain,
                              )
                            : spec.isSakuraNightGarden
                            ? const FittedBox(child: SakuraTitleSprigAsset())
                            : Icon(Icons.auto_awesome, size: 22, color: accent),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 18 : 36),
                SizedBox(
                  width: width + .1,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: gap,
                    runSpacing: 20,
                    children: [
                      for (int i = 0; i < _themes.length; i++)
                        _arrive(
                          .09 + i * .055,
                          SizedBox(
                            key: _anchors[i],
                            width: w,
                            height: h,
                            child: _Portrait(
                              theme: _themes[i],
                              accent: _accent(_themes[i]),
                              selected: spec.id == _themes[i].id,
                              onTap: () => _pick(i),
                              reduced: _reduced,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: compact ? 20 : 36),
                _arrive(
                  .46,
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 22,
                    runSpacing: 10,
                    children: [
                      if (spec.isIllustrated && !_reduced)
                        Material(
                          color: const Color(0x82101826),
                          borderRadius: BorderRadius.circular(26),
                          child: InkWell(
                            key: const ValueKey('theme-animation'),
                            borderRadius: BorderRadius.circular(26),
                            onTap: () => setState(() {
                              _animate = !_animate;
                              _updateMotion();
                            }),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(17, 2, 8, 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Animated',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Switch(
                                    value: _animate,
                                    activeThumbColor: accent,
                                    activeTrackColor: accent.withAlpha(96),
                                    onChanged: (v) => setState(() {
                                      _animate = v;
                                      _updateMotion();
                                    }),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (widget.preview)
                        TextButton.icon(
                          key: const ValueKey('setup-test-close'),
                          style: TextButton.styleFrom(foregroundColor: accent),
                          onPressed: widget.onSkip,
                          icon: const Icon(Icons.close_rounded, size: 20),
                          label: const Text('Exit test'),
                        ),
                      FilledButton.icon(
                        key: const ValueKey('theme-continue'),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: const Color(0xff101521),
                          minimumSize: const Size(154, 52),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 12,
                          ),
                          textStyle: SakuraNightGardenSpec.theme.typography.body
                              .copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                              ),
                        ),
                        onPressed: () => _step(true),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: const Text('Continue'),
                      ),
                    ],
                  ),
                ),
                if (widget.error != null)
                  const Text('Could not save your settings. Try again.'),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Portrait extends StatefulWidget {
  const _Portrait({
    required this.theme,
    required this.onTap,
    required this.selected,
    required this.accent,
    required this.reduced,
  });
  final ThemeSpec theme;
  final VoidCallback onTap;
  final bool selected, reduced;
  final Color accent;
  @override
  State<_Portrait> createState() => _PortraitState();
}

class _PortraitState extends State<_Portrait>
    with SingleTickerProviderStateMixin {
  late final AnimationController lift = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );
  bool over = false, focus = false, pressed = false;
  void _move() {
    final to = pressed
        ? -.25
        : widget.selected
        ? 1.0
        : over || focus
        ? .60
        : 0.0;
    if (widget.reduced) {
      lift.value = 0;
      return;
    }
    lift.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 252, damping: 24),
        lift.value,
        to,
        lift.velocity,
        tolerance: const Tolerance(distance: .001, velocity: .005),
      ),
    );
  }

  @override
  void didUpdateWidget(_Portrait old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected || widget.reduced != old.reduced) {
      _move();
    }
  }

  @override
  void dispose() {
    lift.dispose();
    super.dispose();
  }

  Widget _art(ThemeSpec theme) {
    if (theme.isWater) {
      return Image.asset(
        'assets/water/${theme.id}-rail.webp',
        fit: BoxFit.cover,
        alignment: Alignment.bottomCenter,
        filterQuality: FilterQuality.high,
      );
    }
    if (theme.isStandard) {
      return Image.asset(
        'assets/scenes/backdrop-alchemy-greenhouse.png',
        fit: BoxFit.cover,
        alignment: Alignment.centerRight,
      );
    }
    if (theme.isIlluminatedLedger) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/ledger/ledger-vellum-texture.png',
            fit: BoxFit.cover,
          ),
          Image.asset(
            'assets/ledger/ledger-botanical-marginalia.png',
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
          ),
          Align(
            alignment: const Alignment(0, -.25),
            child: FractionallySizedBox(
              widthFactor: .55,
              child: Image.asset('assets/ledger/ledger-drop-cap-b.png'),
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const SakuraNightGardenBackdrop(sidebarRegionWidth: 0),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(.16, -.48),
              radius: .91,
              colors: [Color(0x885d324e), Color(0x0022162d)],
            ),
          ),
        ),
        Positioned.fill(
          bottom: 30,
          child: Image.asset(
            SakuraBotanicalAssets.sidebarBranch,
            fit: BoxFit.contain,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme, a = widget.accent;
    final label = t.isStandard ? 'Classic Atelier' : t.displayName;
    final col = widget.selected ? a : const Color(0x99dbd6d3);
    const shape = BorderRadius.vertical(
      top: Radius.circular(106),
      bottom: Radius.circular(15),
    );
    return Semantics(
      selected: widget.selected,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: lift,
        child: RepaintBoundary(child: _art(t)),
        builder: (context, art) {
          final v = widget.reduced ? 0.0 : lift.value;
          final halo = v.clamp(0.0, 1.0);
          return Transform.translate(
            offset: Offset(0, -10 * v),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: shape,
                boxShadow: [
                  const BoxShadow(
                    color: Color(0x99000000),
                    blurRadius: 18,
                    offset: Offset(0, 9),
                  ),
                  if (halo > 0)
                    BoxShadow(
                      color: a.withValues(alpha: .28 * halo),
                      blurRadius: 23 * halo,
                      spreadRadius: 2,
                    ),
                ],
              ),
              child: ClipRRect(
                borderRadius: shape,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: t.palette.canvasDeep,
                      child: Transform.scale(
                        scale: 1.04 + .055 * v,
                        child: art,
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, .45, .79, 1],
                          colors: [
                            Colors.black.withValues(alpha: .12),
                            Colors.transparent,
                            const Color(0x9a030717),
                            const Color(0xfb040813),
                          ],
                        ),
                      ),
                    ),
                    Align(
                      alignment: const Alignment(0, .82),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: SakuraNightGardenSpec.theme.typography.section
                              .copyWith(
                                fontSize: 18,
                                height: 1.15,
                                color: widget.selected
                                    ? a
                                    : const Color(0xfffff6ec),
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 8),
                                ],
                              ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: shape,
                          border: Border.all(
                            width: widget.selected || focus ? 2 : 1,
                            color: focus ? a : col,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      left: 6,
                      right: 6,
                      top: 6,
                      bottom: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(98),
                            bottom: Radius.circular(10),
                          ),
                          border: Border.all(
                            color: a.withAlpha(widget.selected ? 150 : 60),
                            width: .8,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 15,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: AnimatedScale(
                          scale: widget.selected ? 1 : 0,
                          duration: Duration(
                            milliseconds: widget.reduced ? 0 : 340,
                          ),
                          curve: Curves.easeOutBack,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: a,
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.check_rounded,
                                color: Color(0xff121423),
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: ValueKey('theme-pick-${t.id}'),
                        splashFactory: NoSplash.splashFactory,
                        hoverColor: a.withAlpha(14),
                        focusColor: a.withAlpha(25),
                        onTap: widget.onTap,
                        onHover: (b) {
                          over = b;
                          _move();
                        },
                        onHighlightChanged: (b) {
                          pressed = b;
                          _move();
                        },
                        onFocusChange: (b) {
                          focus = b;
                          _move();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

double _radius(Offset origin, Size size, double time) {
  final reach = Offset(
    math.max(origin.dx, size.width - origin.dx),
    math.max(origin.dy, size.height - origin.dy),
  ).distance;
  return (reach + 8) *
      const Interval(0, .89, curve: Curves.easeOutCubic).transform(time);
}

class _SceneClip extends CustomClipper<Path> {
  _SceneClip(this.progress, this.center, this.active) : super(reclip: progress);
  final Animation<double> progress;
  final Offset center;
  final bool active;
  @override
  Path getClip(Size size) {
    if (!active || progress.value >= .89) {
      return Path()..addRect(Offset.zero & size);
    }
    return Path()..addOval(
      Rect.fromCircle(
        center: center,
        radius: _radius(center, size, progress.value),
      ),
    );
  }

  @override
  bool shouldReclip(_SceneClip old) =>
      old.center != center || old.active != active;
}

/// A thin reflected rim follows the scene boundary. Only this painter and the
/// clip listen to the transition. No image filters or full-screen copies.
class _Waterline extends CustomPainter {
  _Waterline(this.progress, this.center, this.accent, this.petals)
    : super(repaint: progress);
  final Animation<double> progress;
  final Offset center;
  final Color accent;
  final bool petals;
  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t == 0 || t >= 1) return;
    final r = _radius(center, size, t);
    final alpha = math.sin(math.pi * math.sqrt(t));
    final p = Paint();
    if (r > 2) {
      p.shader = RadialGradient(
        colors: [
          Colors.transparent,
          accent.withValues(alpha: alpha * .06),
          accent.withValues(alpha: alpha * .17),
          Colors.transparent,
        ],
        stops: const [0, .82, .987, 1],
      ).createShader(Rect.fromCircle(center: center, radius: r + 10));
      canvas.drawCircle(center, r + 10, p);
      p.shader = null;
      for (int i = 0; i < 3; i++) {
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 0 ? 1.6 : .8
          ..color = accent.withValues(alpha: .42 * alpha / (1 + i));
        canvas.drawCircle(center, r * (1 - i * .045), p);
      }
    }
    p.style = PaintingStyle.fill;
    for (int i = 0; i < 42; i++) {
      final a = 2.399963 * i;
      final f = (i * 17 % 41) / 41;
      final age = ((t - f * .11) / (1 - f * .11)).clamp(0.0, 1.0);
      if (age <= 0) continue;
      final distance = 84 + (1 - math.exp(-4.3 * age)) * (85 + 217 * f);
      final pos =
          center +
          Offset(
            math.cos(a) * distance,
            math.sin(a) * distance +
                (petals ? 105 * age * age : -36 * age * age),
          );
      final s = math.sin(math.pi * math.sqrt(age)) * (.8 + 1.6 * f);
      p.color = accent.withValues(alpha: .84 * alpha);
      if (petals) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(a + age * 4);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 2 * s, height: 4 * s),
          p,
        );
        canvas.restore();
      } else {
        canvas.drawCircle(pos, s, p);
        if (i % 5 == 1) {
          p.strokeWidth = .8;
          canvas.drawLine(pos - Offset(s * 3, 0), pos + Offset(s * 3, 0), p);
          canvas.drawLine(pos - Offset(0, s * 4), pos + Offset(0, s * 4), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Waterline old) =>
      old.center != center || old.accent != accent || old.petals != petals;
}
