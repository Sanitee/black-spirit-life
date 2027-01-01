import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bdo_fishing_core/src/runtime/fish_calendar_bridge.dart';
import 'package:bdo_fishing_core/src/runtime/fish_calendar_store.dart';
import 'package:bdo_fishing_core/src/runtime/fish_companion_runtime.dart';
import 'package:bdo_fishing_core/src/runtime/fish_game_pin_bridge.dart';
import 'package:bdo_fishing_core/src/runtime/fish_game_pins.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

final bool _isFlutterTest = Platform.environment['FLUTTER_TEST'] == 'true';

const fishyStuffSourceUrl = 'https://fishystuff.fish/map/';
const fishyStuffSourceMessage = 'fishystuff:open-source';

/// Only the user-activated FishyStuff source-credit anchor opts into the host
/// bridge.
/// A standalone browser keeps its ordinary HTTPS anchor behavior.
const fishyStuffSourceLinkScript = r'''
(() => {
  if (window.top !== window || !window.chrome?.webview?.postMessage) return;
  document.addEventListener('click', event => {
    const link = event.target instanceof Element
      ? event.target.closest('a.brand-icon-link') : null;
    if (event.defaultPrevented || !link ||
        link.href !== 'https://fishystuff.fish/map/') return;
    event.preventDefault();
    window.chrome.webview.postMessage('fishystuff:open-source');
  });
})()
''';

/// Fixed-target dispatcher: web content cannot supply a URL or native action.
class FishyStuffSourceLink {
  // This existing Windows channel is host-owned; no Gathering code is imported.
  static const _channel = MethodChannel('bdo_gathering/native');
  bool _opening = false;

  /// Null means an unrelated message or an already-pending explicit request.
  Future<bool?> handleMessage(Object? message) async {
    if (message != fishyStuffSourceMessage || _opening) return null;
    _opening = true;
    try {
      return await _channel.invokeMethod<bool>('openExternal', {
            'url': fishyStuffSourceUrl,
          }) ??
          false;
    } on Object {
      return false;
    } finally {
      _opening = false;
    }
  }
}

/// The terminal readiness state of the accepted standalone Fish page.
enum FishCompanionPageStatus { starting, ready, failed }

/// The retained Fishing document accepts only known tabs or a catalog ID.
sealed class FishDestination {}

enum FishPage implements FishDestination {
  map,
  capture,
  journal,
  stats,
  calendar,
}

final class FishLookup implements FishDestination {
  const FishLookup(this.itemId);
  final int itemId;
}

const _atelier = bool.fromEnvironment('BSL_ATELIER_TRIAL', defaultValue: true);

@visibleForTesting
String fishNavigationScript(FishDestination destination, Uri expected) {
  final action = switch (destination) {
    final FishPage page =>
      'return navigateFromAtelier(${jsonEncode(page.name)});',
    FishLookup(:final itemId) => _fishLookupScript(itemId),
  };
  return """
(() => {
  if (window.top !== window || location.origin !== ${jsonEncode(expected.origin)} ||
      location.pathname !== ${jsonEncode(expected.path)} ||
      typeof navigateFromAtelier !== 'function') return false;
  $action
})()
""";
}

// Use the document's own suggestion handler so repeated searches refocus the
// same fish. The regular page switch skips its edit guard on an active map.
String _fishLookupScript(int itemId) =>
    """
  if (typeof selectMapFishSuggestion !== 'function' ||
      typeof state === 'undefined') return false;
  const fish = state.fishById.get($itemId);
  if (!fish || fish.isFish === false || !navigateFromAtelier("map")) return false;
  if (state.pendingMapLocation || state.timePicker.target ||
      [...document.querySelectorAll('[role="dialog"], .cp-edit, .game-pin-slots')]
          .some(el => el.getClientRects().length)) {
    showToast("Finish the open selection or edit before finding a fish.");
    return false;
  }
  const methods = fish.methods || [];
  if (!methods.includes(state.method.map)) {
    const method = methods.includes("harpoon") ? "harpoon" : "rod";
    if (method !== state.method.map) {
      document.querySelector('[data-method-switch="map"] [data-method="' + method + '"]')?.click();
    }
  }
  if (!mapFishGradeMatches(fish)) {
    state.mapGrades.add(itemGradeClass(fish.grade));
    syncMapGradeButtons();
  }
  state.mapFishSuggestions = [fish];
  selectMapFishSuggestion(0);
  return true;
""";

/// Test seam for completing the page-readiness handoff without a native
/// WebView2 instance.
typedef FishCompanionPageReadinessOverride =
    Future<FishCompanionPageStatus> Function();

typedef _FishCompanionScriptExecutor = Future<Object?> Function(String script);

/// Whether this Fish surface created the process-wide WebView2 environment or
/// safely joined one already created for another Stable workspace.
@visibleForTesting
enum FishCompanionWebViewEnvironmentOwnership { isolated, shared }

@visibleForTesting
bool canReuseExistingFishCompanionWebViewEnvironment(Object error) =>
    error is PlatformException &&
    error.code == 'environment_already_initialized';

@visibleForTesting
Future<FishCompanionWebViewEnvironmentOwnership>
initializeFishCompanionWebViewEnvironment(
  Future<void> Function() initializeSharedEnvironment,
) async {
  try {
    await initializeSharedEnvironment();
    return FishCompanionWebViewEnvironmentOwnership.isolated;
  } on PlatformException catch (error) {
    if (!canReuseExistingFishCompanionWebViewEnvironment(error)) rethrow;
    return FishCompanionWebViewEnvironmentOwnership.shared;
  }
}

const String _fishCompanionPageStatusScript = r'''
(() => {
  const app = document.getElementById('app');
  const boot = document.getElementById('boot');
  if (
    document.readyState === 'complete' &&
    boot === null &&
    app !== null &&
    !app.classList.contains('is-hidden')
  ) {
    return 'ready';
  }
  const bootText = document.getElementById('bootText');
  if (bootText !== null && bootText.style.color !== '') {
    return 'failed';
  }
  return 'starting';
})()
''';

/// Waits until the standalone page has either removed its own boot overlay or
/// displayed its own terminal bootstrap failure.
Future<FishCompanionPageStatus> waitForFishCompanionPageTerminalStatus(
  Future<Object?> Function(String script) executeScript, {
  Duration pollInterval = const Duration(milliseconds: 80),
  Duration timeout = const Duration(seconds: 60),
  bool Function()? isCurrent,
}) async {
  assert(!pollInterval.isNegative);
  assert(timeout > Duration.zero);
  final elapsed = Stopwatch()..start();
  while (elapsed.elapsed < timeout) {
    if (isCurrent?.call() == false) throw const FishCompanionStartupCanceled();
    final remaining = timeout - elapsed.elapsed;
    Object? result;
    try {
      result = await executeScript(
        _fishCompanionPageStatusScript,
      ).timeout(remaining);
    } on Object {
      // Script execution can race the first document navigation. Keep polling
      // until the single overall deadline rather than treating that as a page
      // failure.
    }
    switch (result) {
      case 'ready':
        return FishCompanionPageStatus.ready;
      case 'failed':
        return FishCompanionPageStatus.failed;
    }
    final delayRemaining = timeout - elapsed.elapsed;
    if (delayRemaining <= Duration.zero) break;
    await Future<void>.delayed(
      pollInterval.compareTo(delayRemaining) < 0
          ? pollInterval
          : delayRemaining,
    );
  }
  throw TimeoutException('Fish Map did not finish loading.', timeout);
}

/// Replace just the previously applied palette, preserving local UI and map opacity.
@visibleForTesting
String fishAppearanceScript(Map<String, String>? appearance) =>
    """
(() => {
  const root = document.documentElement;
  if (!root || window.top !== window) return;
  const colors = ${jsonEncode(appearance)};
  for (const key of (window.bslAppearanceKeys || [])) root.style.removeProperty(key);
  window.bslAppearanceKeys = Object.keys(colors || {});
  if (!colors) { delete root.dataset.bslAppearance; return; }
  for (const [key, value] of Object.entries(colors)) root.style.setProperty(key, value);
  root.dataset.bslAppearance = colors['color-scheme'];
  root.toggleAttribute('data-atelier', ${const bool.fromEnvironment('BSL_ATELIER_TRIAL', defaultValue: true)});
})()
""";

/// The accepted standalone Fish Companion, hosted without a replacement UI.
class FishCompanionView extends StatefulWidget {
  const FishCompanionView({
    required this.runtimeHost,
    this.appearance,
    this.loadingArtwork,
    this.onPageStatusChanged,
    this.pageReadinessOverride,
    this.page,
    super.key,
  });

  final FishCompanionRuntimeHost runtimeHost;
  final Map<String, String>? appearance;
  final Widget? loadingArtwork;
  final ValueChanged<FishCompanionPageStatus>? onPageStatusChanged;
  final FishCompanionPageReadinessOverride? pageReadinessOverride;
  final ValueNotifier<FishDestination?>? page;

  @override
  State<FishCompanionView> createState() => _FishCompanionViewState();
}

class _FishCompanionViewState extends State<FishCompanionView>
    implements FishCompanionSurfaceLifecycle {
  WebviewController? _controller;
  WebviewController? _initializingController;
  StreamSubscription<dynamic>? _sourceLinkMessages;
  final _sourceLink = FishyStuffSourceLink();
  bool _sourceLinkFailureShown = false;
  bool _suspended = false;
  Object? _error;
  FishCompanionPageStatus _pageStatus = FishCompanionPageStatus.starting;
  int _initializationGeneration = 0;
  Uri? _document;

  void _openRequestedPage() {
    final request = widget.page;
    final destination = request?.value;
    final controller = _controller;
    final document = _document;
    if (!_atelier ||
        !mounted ||
        _suspended ||
        _pageStatus != FishCompanionPageStatus.ready ||
        request == null ||
        destination == null ||
        controller == null ||
        document == null) {
      return;
    }
    // Taking the request before dispatch makes repeated jumps work even when
    // the user changed tabs inside the retained document between selections.
    request.value = null;
    unawaited(_openPage(controller, document, destination));
  }

  Future<void> _openPage(
    WebviewController controller,
    Uri document,
    FishDestination page,
  ) async {
    if (!mounted || !identical(controller, _controller)) return;
    try {
      await controller.executeScript(fishNavigationScript(page, document));
    } on PlatformException {
      // The active document may have closed while dispatch was in flight.
    } on StateError {
      // A replacement surface must not replay a stale navigation.
    }
  }

  @override
  void initState() {
    super.initState();
    if (_atelier) widget.page?.addListener(_openRequestedPage);
    widget.runtimeHost.attachSurface(this);
    if (_isFlutterTest) {
      unawaited(_initializeTestPageStatus());
    } else {
      unawaited(_initialize());
    }
  }

  @override
  void didUpdateWidget(covariant FishCompanionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_atelier && oldWidget.page != widget.page) {
      oldWidget.page?.removeListener(_openRequestedPage);
      widget.page?.addListener(_openRequestedPage);
      if (identical(oldWidget.runtimeHost, widget.runtimeHost)) {
        _openRequestedPage();
      }
    }
    if (identical(oldWidget.runtimeHost, widget.runtimeHost)) {
      final controller = _controller;
      if (controller != null &&
          !mapEquals(oldWidget.appearance, widget.appearance)) {
        unawaited(_applyAppearance(controller));
      }
      return;
    }
    oldWidget.runtimeHost.detachSurface(this);
    widget.runtimeHost.attachSurface(this);
    unawaited(_restartForRuntimeHostChange());
  }

  Future<void> _applyAppearance(WebviewController controller) async {
    if (!mounted || !identical(controller, _controller)) return;
    try {
      await controller.executeScript(fishAppearanceScript(widget.appearance));
    } on PlatformException {
      // A replacement document requests the current appearance after navigation.
    } on StateError {
      // The window closed with a platform call outstanding.
    }
  }

  Future<void> _restartForRuntimeHostChange() async {
    await _releaseWebViewSurface(updateState: true);
    if (!mounted) return;
    if (_isFlutterTest) {
      await _initializeTestPageStatus();
    } else {
      await _initialize();
    }
  }

  Future<void> _initialize() async {
    _suspended = false;
    final generation = ++_initializationGeneration;
    _updatePageStatus(FishCompanionPageStatus.starting);
    final controller = WebviewController();
    _initializingController = controller;
    try {
      final runtime = await widget.runtimeHost.ready();
      if (!mounted || generation != _initializationGeneration) return;
      final calendar = FishCalendarBridge(
        FishCalendarStore(runtime.personalDataRoot),
      );
      final gamePins = FishGamePinBridge(
        FishGamePins(
          documents: FishGamePins.windowsDocuments,
          loadCatalog: () => rootBundle.loadString(
            'packages/bdo_fishing_core/assets/fish_companion/static/game-pin-points.json',
          ),
          gameIsRunning: FishGamePins.windowsGameIsRunning,
          preferenceFile: () async =>
              File('${runtime.personalDataRoot.path}/game-pin-account.json'),
        ),
      );
      await runtime.webViewDataRoot.create(recursive: true);
      await initializeFishCompanionWebViewEnvironment(
        () => WebviewController.initializeEnvironment(
          userDataPath: runtime.webViewDataRoot.absolute.path,
          additionalArguments:
              '--disk-cache-size=16777216 --media-cache-size=8388608',
        ),
      );
      await controller.initialize();
      await controller.setCacheDisabled(true);
      // Bootstrap prewarms this page offstage. Do not start Windows Graphics
      // Capture merely to size/load it; the mounted Webview enables delivery
      // only when Fish is actually visible. Page loading remains unchanged.
      await controller.setFrameDeliveryEnabled(false);
      await controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.allow);
      await controller.setDefaultContextMenusEnabled(true);
      await controller.setBackgroundColor(const Color(0xFF0A0E12));
      await controller.addScriptToExecuteOnDocumentCreated(
        fishyStuffSourceLinkScript,
      );
      final origin = jsonEncode(runtime.uri.origin);
      await controller.addScriptToExecuteOnDocumentCreated(
        "if (window.top === window && location.origin === $origin) {"
        "document.addEventListener('DOMContentLoaded', () => {"
        "${fishAppearanceScript(widget.appearance)};"
        "window.chrome.webview.postMessage('bsl:request-appearance');"
        "}, {once: true});}",
      );
      await _sourceLinkMessages?.cancel();
      _sourceLinkMessages = controller.webMessage.listen((message) {
        if (message == 'bsl:request-appearance') {
          unawaited(_applyAppearance(controller));
          return;
        }
        if (message is String && message.startsWith(fishCalendarPrefix)) {
          unawaited(
            _handleCalendarMessage(
              controller,
              runtime.uri,
              generation,
              message,
              calendar,
            ),
          );
        } else if (message is String &&
            message.startsWith(fishGamePinMessagePrefix)) {
          unawaited(
            _handleGamePinMessage(
              controller,
              runtime.uri,
              generation,
              message,
              gamePins,
            ),
          );
        } else {
          unawaited(_handleSourceLinkMessage(message));
        }
      });
      await _primeHeadlessSurfaceSize(controller);
      await controller.loadUrl(runtime.uri.toString());

      if (!mounted ||
          generation != _initializationGeneration ||
          !identical(_initializingController, controller)) {
        await controller.dispose();
        return;
      }
      setState(() {
        _initializingController = null;
        _controller = controller;
        _document = runtime.uri;
        _error = null;
      });
      final pageStatus = await _waitForPageTerminalStatus(
        controller,
        generation,
      );
      if (!mounted || generation != _initializationGeneration) return;
      await _applyAppearance(controller);
      if (!mounted || generation != _initializationGeneration) return;
      _updatePageStatus(pageStatus);
    } catch (error) {
      if (!mounted || generation != _initializationGeneration) return;
      await _sourceLinkMessages?.cancel();
      _sourceLinkMessages = null;
      final stillOwned =
          identical(_initializingController, controller) ||
          identical(_controller, controller);
      if (identical(_initializingController, controller)) {
        _initializingController = null;
      }
      if (identical(_controller, controller)) _controller = null;
      if (stillOwned) await controller.dispose();
      if (!mounted || generation != _initializationGeneration) return;
      setState(() {
        _error = error;
      });
      _updatePageStatus(FishCompanionPageStatus.failed);
    }
  }

  Future<void> _handleCalendarMessage(
    WebviewController controller,
    Uri expected,
    int generation,
    String message,
    FishCalendarBridge calendar,
  ) async {
    bool active() =>
        mounted &&
        generation == _initializationGeneration &&
        identical(_controller, controller);
    if (!active()) return;
    try {
      final current = await controller.executeScript(
        'window.top === window ? location.href : ""',
      );
      if (!active() ||
          current is! String ||
          Uri.tryParse(current)?.origin != expected.origin ||
          Uri.parse(current).path != expected.path) {
        return;
      }
      final reply = await calendar.handle(message);
      if (reply == null || !active()) return;
      await controller.executeScript(
        'if (window.top === window && location.href === ${jsonEncode(current)}) {'
        'window.dispatchEvent(new CustomEvent("bsl-calendar-response",{detail:${jsonEncode(reply)}}));}',
      );
    } on Object {
      // A closed or navigated page must never receive the response.
    }
  }

  Future<void> _handleGamePinMessage(
    WebviewController controller,
    Uri expected,
    int generation,
    Object? message,
    FishGamePinBridge gamePins,
  ) async {
    bool active() =>
        mounted &&
        generation == _initializationGeneration &&
        identical(_controller, controller);
    if (!active()) return;
    try {
      final current = await controller.executeScript(
        'window.top === window ? location.href : ""',
      );
      final uri = current is String ? Uri.tryParse(current) : null;
      if (!active() ||
          uri == null ||
          uri.scheme != expected.scheme ||
          uri.host != expected.host ||
          uri.port != expected.port ||
          uri.path != expected.path) {
        return;
      }
      final response = await gamePins.handle(message);
      if (response != null && active()) {
        await controller.executeScript(
          'window.dispatchEvent(new CustomEvent("bsl-game-pin-response", {detail: ${jsonEncode(response)}}))',
        );
      }
    } on Object {
      // A disposed/replaced page cannot receive or redirect the response.
    }
  }

  Future<void> _handleSourceLinkMessage(Object? message) async {
    final opened = await _sourceLink.handleMessage(message);
    if (opened != false || !mounted || _sourceLinkFailureShown) return;
    _sourceLinkFailureShown = true;
    final bool retry;
    try {
      retry =
          await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Could not open FishyStuff'),
              content: const SelectableText(fishyStuffSourceUrl),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Close'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      _sourceLinkFailureShown = false;
    }
    if (retry && mounted) {
      await _handleSourceLinkMessage(fishyStuffSourceMessage);
    }
  }

  Future<void> _initializeTestPageStatus() async {
    _suspended = false;
    final generation = ++_initializationGeneration;
    await WidgetsBinding.instance.endOfFrame;
    try {
      final pageStatus =
          await widget.pageReadinessOverride?.call() ??
          FishCompanionPageStatus.ready;
      if (!mounted || generation != _initializationGeneration) return;
      _updatePageStatus(pageStatus);
    } catch (error) {
      if (!mounted || generation != _initializationGeneration) return;
      setState(() => _error = error);
      _updatePageStatus(FishCompanionPageStatus.failed);
    }
  }

  Future<void> _primeHeadlessSurfaceSize(WebviewController controller) async {
    if (!mounted) return;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        renderObject.size.isEmpty) {
      return;
    }
    await controller.setSize(
      renderObject.size,
      scaleFactor: MediaQuery.devicePixelRatioOf(context),
    );
  }

  Future<FishCompanionPageStatus> _waitForPageTerminalStatus(
    WebviewController controller,
    int generation,
  ) {
    final override = widget.pageReadinessOverride;
    if (override != null) return override();
    final _FishCompanionScriptExecutor executor = controller.executeScript;
    return waitForFishCompanionPageTerminalStatus(
      executor,
      isCurrent: () => mounted && generation == _initializationGeneration,
    );
  }

  void _updatePageStatus(FishCompanionPageStatus status) {
    if (_pageStatus == status) return;
    if (mounted) {
      setState(() => _pageStatus = status);
    } else {
      _pageStatus = status;
    }
    widget.onPageStatusChanged?.call(status);
    if (status == FishCompanionPageStatus.ready) _openRequestedPage();
  }

  Future<void> _retry() async {
    setState(() => _error = null);
    if (_isFlutterTest) {
      await _initializeTestPageStatus();
    } else {
      await _initialize();
    }
  }

  @override
  Future<void> freezeForLifecycle() =>
      _releaseWebViewSurface(updateState: true);

  @override
  Future<void> resumeAfterLifecycleFailure() async {
    if (!mounted || _controller != null || _initializingController != null) {
      return;
    }
    setState(() => _suspended = false);
    if (_isFlutterTest) {
      await _initializeTestPageStatus();
    } else {
      await _initialize();
    }
  }

  Future<void> _releaseWebViewSurface({required bool updateState}) async {
    _initializationGeneration += 1;
    final messages = _sourceLinkMessages;
    _sourceLinkMessages = null;
    final controllers = <WebviewController>{
      ?_initializingController,
      ?_controller,
    };
    _initializingController = null;
    _controller = null;
    _document = null;
    if (updateState && mounted) {
      setState(() {
        _error = null;
        _suspended = true;
        _pageStatus = FishCompanionPageStatus.starting;
      });
    }
    await messages?.cancel();
    for (final controller in controllers) {
      try {
        if (controller.value.isInitialized) {
          await controller.stop().timeout(const Duration(seconds: 2));
        }
      } on Object {
        // A controller still initializing or already closing needs no stop.
      }
      await controller.dispose();
    }
    if (controllers.isNotEmpty) await WebviewController.releaseFocus();
  }

  @override
  void dispose() {
    if (_atelier) widget.page?.removeListener(_openRequestedPage);
    widget.runtimeHost.detachSurface(this);
    unawaited(_releaseWebViewSurface(updateState: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_suspended) {
      return _FishCompanionStarting(
        closing: true,
        artwork: widget.loadingArtwork,
      );
    }
    final controller = _controller;
    if (controller != null) {
      return FishCompanionPageSurface(
        pageStatus: _pageStatus,
        loadingArtwork: widget.loadingArtwork,
        content: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Webview(
            controller,
            key: const Key('fish-companion-webview'),
            pauseFrameDeliveryWhenOffstage: true,
          ),
        ),
      );
    }
    if (_error != null) {
      return _FishCompanionUnavailable(onRetry: _retry, error: _error!);
    }
    return _FishCompanionStarting(artwork: widget.loadingArtwork);
  }
}

/// The exact production layering used while the standalone Fish page starts.
///
/// This remains public only so widget tests can exercise the same loaded-page
/// branch without constructing a native WebView2 controller.
@visibleForTesting
class FishCompanionPageSurface extends StatelessWidget {
  const FishCompanionPageSurface({
    required this.pageStatus,
    required this.content,
    this.loadingArtwork,
    super.key,
  });

  final FishCompanionPageStatus pageStatus;
  final Widget content;
  final Widget? loadingArtwork;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        content,
        if (pageStatus == FishCompanionPageStatus.starting)
          Positioned.fill(
            child: AbsorbPointer(
              child: _FishCompanionStarting(artwork: loadingArtwork),
            ),
          ),
      ],
    );
  }
}

class _FishCompanionStarting extends StatelessWidget {
  const _FishCompanionStarting({this.artwork, this.closing = false});

  final Widget? artwork;
  final bool closing;

  @override
  Widget build(BuildContext context) {
    final label = closing ? 'Closing Fish Map…' : 'Opening Fish Map…';
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Semantics(
        key: const Key('fish-companion-loading-semantics'),
        excludeSemantics: true,
        liveRegion: true,
        label: label,
        child: Center(
          key: ValueKey(
            closing ? 'fish-companion-closing' : 'fish-companion-starting',
          ),
          child: TickerMode.valuesOf(context).enabled
              ? artwork ?? Text(label)
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _FishCompanionUnavailable extends StatelessWidget {
  const _FishCompanionUnavailable({required this.onRetry, required this.error});

  final Future<void> Function() onRetry;
  final Object error;

  @override
  Widget build(BuildContext context) {
    final isWebViewRuntimeMissing =
        error is PlatformException &&
        (error as PlatformException).code == 'environment_creation_failed';
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.phishing_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 38,
                ),
                const SizedBox(height: 14),
                Text(
                  isWebViewRuntimeMissing
                      ? 'Microsoft Edge WebView2 is required to open Fish Map.'
                      : 'Fish Map could not start.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
