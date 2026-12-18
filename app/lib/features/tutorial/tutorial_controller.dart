import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../native.dart';
import 'tutorial_catalog.dart';
import 'tutorial_models.dart';
import 'tutorial_motion.dart';
import 'tutorial_sandbox.dart';
import 'tutorial_storage.dart';
import 'tutorial_target_registry.dart';

/// Host callback interface allowing [TutorialController] to coordinate tab switching,
/// route pushes/pops, and app shell transitions without owning Flutter's navigators.
abstract interface class TutorialNavigationDelegate {
  int get currentTabIndex;
  Future<void> switchToTab(int tabIndex);
  Future<void> popTabToRoot(int tabIndex);
  Future<void> openRoute(TutorialRouteTarget target, TutorialSandbox sandbox);
  Future<void> popSubRoutes();
  AppStatus? get liveStatus;
  Future<void> onSandboxActivated(TutorialSandbox sandbox);
  Future<void> onSandboxDeactivated();
  Future<void> refreshSandboxData();
}

/// Deterministic lifecycle controller for ReplyX's interactive walkthrough and
/// contextual feature tutorials.
class TutorialController extends ChangeNotifier {
  TutorialController({TutorialStorage? storage, TutorialSandbox? sandbox})
    : _storage = storage ?? const MethodChannelTutorialStorage(),
      _sandbox = sandbox ?? TutorialSandbox() {
    _sandbox.addListener(_handleSandboxEvent);
  }

  final TutorialStorage _storage;
  final TutorialSandbox _sandbox;

  /// Creates a dedicated [NavigatorObserver] for a single [Navigator] instance.
  NavigatorObserver createNavigatorObserver() =>
      _TutorialNavigatorObserver(this);

  TutorialNavigationDelegate? _navDelegate;
  BuildContext? _overlayContext;

  TutorialLifecycleState _state = TutorialLifecycleState.idle;
  TutorialProgress _progress = const TutorialProgress(initialized: false);
  TutorialModule? _activeModule;
  List<TutorialStep> _activeSteps = const [];
  int _stepIndex = 0;
  TutorialDirection _direction = TutorialDirection.forward;

  Rect? _targetRect;
  List<Rect> _secondaryRects = const [];
  bool _targetMissingFallback = false;
  bool _interactionCompleted = false;
  String? _statusMessage;
  Object? _error;

  int _generation = 0;
  bool _stepNavCooldown = false;
  Timer? _debounceTimer;
  Timer? _autoAdvanceTimer;
  final Set<Route<dynamic>> _activeModals = <Route<dynamic>>{};
  bool _contextualSheetOpen = false;
  bool _initialized = false;

  TutorialLifecycleState get state => _state;
  TutorialProgress get progress => _progress;
  TutorialModule? get activeModule => _activeModule;
  List<TutorialStep> get activeSteps => _activeSteps;
  int get stepIndex => _stepIndex;
  TutorialStep? get currentStep =>
      (_stepIndex >= 0 && _stepIndex < _activeSteps.length)
      ? _activeSteps[_stepIndex]
      : null;
  TutorialDirection get direction => _direction;
  Rect? get targetRect => _targetRect;
  List<Rect> get secondaryRects => _secondaryRects;
  bool get targetMissingFallback => _targetMissingFallback;
  bool get interactionCompleted => _interactionCompleted;
  String? get statusMessage => _statusMessage;
  Object? get error => _error;
  TutorialSandbox get sandbox => _sandbox;
  bool get isContextualSheetOpen => _contextualSheetOpen;

  bool get isActive =>
      _state != TutorialLifecycleState.idle &&
      _state != TutorialLifecycleState.completed &&
      _state != TutorialLifecycleState.skipped &&
      _state != TutorialLifecycleState.cancelled &&
      _state != TutorialLifecycleState.failed;

  bool get isOverlayVisible =>
      _state == TutorialLifecycleState.welcome ||
      _state == TutorialLifecycleState.completed ||
      _state == TutorialLifecycleState.navigatingToTarget ||
      _state == TutorialLifecycleState.resolvingTarget ||
      _state == TutorialLifecycleState.transitioning ||
      _state == TutorialLifecycleState.awaitingInteraction ||
      _state == TutorialLifecycleState.displayingInstruction;

  bool get isSandboxMounted =>
      _activeModule != null &&
      _state != TutorialLifecycleState.idle &&
      _state != TutorialLifecycleState.welcome &&
      _state != TutorialLifecycleState.completed &&
      _state != TutorialLifecycleState.skipped &&
      _state != TutorialLifecycleState.cancelled &&
      _state != TutorialLifecycleState.failed;

  void attachNavigationDelegate(TutorialNavigationDelegate? delegate) {
    _navDelegate = delegate;
  }

  void attachOverlayContext(BuildContext? context) {
    _overlayContext = context;
  }

  void markContextualSheetOpen(bool open) {
    _contextualSheetOpen = open;
  }

  /// Loads persisted tutorial progress once at startup without blocking first frame.
  Future<void> initialize({bool allowAutoWelcome = true}) async {
    if (_initialized) return;
    _initialized = true;
    if (_state != TutorialLifecycleState.idle) return;
    _setState(TutorialLifecycleState.loadingProgress);
    final loaded = await _storage.load();
    _progress = loaded;
    if (!allowAutoWelcome) {
      _setState(TutorialLifecycleState.idle);
      return;
    }
    if (loaded.hasInterruptedSession) {
      final resumed = await _resumeInterruptedSession(loaded);
      if (resumed) return;
    }
    if (loaded.isFirstRun) {
      _setState(TutorialLifecycleState.welcome);
      return;
    }
    _setState(TutorialLifecycleState.idle);
  }

  /// Presents the welcome card manually (e.g., from SetupPage or Help).
  void showWelcome() {
    if (isActive) return;
    _error = null;
    _setState(TutorialLifecycleState.welcome);
  }

  Future<bool> _resumeInterruptedSession(TutorialProgress loaded) async {
    final module = TutorialCatalog.findById(loaded.activeTutorialId ?? '');
    if (module == null) {
      _progress = loaded.copyWith(activeTutorialId: null, activeStepId: null);
      await _storage.save(_progress);
      return false;
    }
    final status = _navDelegate?.liveStatus;
    final steps = module.activeSteps(status);
    final idx = steps.indexWhere((s) => s.id == loaded.activeStepId);
    final startIdx = idx >= 0 ? idx : 0;
    if (steps.isEmpty) return false;
    await startModule(module.id, initialStepIndex: startIdx);
    return true;
  }

  /// Starts the essential walkthrough or any advanced tutorial module inside [TutorialSandbox].
  Future<void> startModule(String moduleId, {int initialStepIndex = 0}) async {
    final module = TutorialCatalog.findById(moduleId);
    if (module == null) {
      _error = 'Unknown tutorial module: $moduleId';
      _setState(TutorialLifecycleState.failed);
      return;
    }

    final gen = ++_generation;
    _error = null;
    _statusMessage = null;
    _direction = TutorialDirection.forward;
    _setState(TutorialLifecycleState.preparingSandbox);

    final liveTheme = _navDelegate?.liveStatus?.theme ?? 'dark';
    _sandbox.reset(preserveTheme: liveTheme);
    Native.setTutorialBackend(_sandbox);
    await _navDelegate?.onSandboxActivated(_sandbox);
    if (gen != _generation) return;

    final sandboxStatus = await _sandbox.status();
    final filteredSteps = module.activeSteps(sandboxStatus);
    if (filteredSteps.isEmpty) {
      await _teardownSandbox();
      _setState(TutorialLifecycleState.idle);
      return;
    }

    _activeModule = module;
    _activeSteps = filteredSteps;
    _stepIndex = initialStepIndex.clamp(0, filteredSteps.length - 1);
    _interactionCompleted = false;
    _targetRect = null;
    _secondaryRects = const [];
    _targetMissingFallback = false;

    _progress = _progress.copyWith(
      initialized: true,
      activeTutorialId: module.id,
      activeStepId: currentStep!.id,
    );
    await _storage.save(_progress);
    if (gen != _generation) return;

    await _navigateAndResolveCurrentStep(gen);
  }

  Future<void> startEssentialWalkthrough() =>
      startModule(TutorialCatalog.essentialId);

  Future<void> skipTutorial() async {
    ++_generation;
    await _teardownSandbox();
    _progress = _progress.copyWith(
      initialized: true,
      skipped: true,
      activeTutorialId: null,
      activeStepId: null,
    );
    await _storage.save(_progress);
    _activeModule = null;
    _activeSteps = const [];
    _targetRect = null;
    _secondaryRects = const [];
    _setState(TutorialLifecycleState.skipped);
    _setState(TutorialLifecycleState.idle);
  }

  Future<void> exitTutorial() async {
    ++_generation;
    await _teardownSandbox();
    _progress = _progress.copyWith(
      initialized: true,
      activeTutorialId: null,
      activeStepId: null,
    );
    await _storage.save(_progress);
    _activeModule = null;
    _activeSteps = const [];
    _targetRect = null;
    _secondaryRects = const [];
    _setState(TutorialLifecycleState.cancelled);
    _setState(TutorialLifecycleState.idle);
  }

  Future<void> finishCompletion() async {
    ++_generation;
    await _teardownSandbox();
    _activeModule = null;
    _activeSteps = const [];
    _targetRect = null;
    _secondaryRects = const [];
    _setState(TutorialLifecycleState.idle);
  }

  Future<void> nextStep() => _advanceStep();

  Future<void> _advanceStep({bool bypassDebounce = false}) async {
    if (!bypassDebounce && !_allowDebounce()) return;
    final module = _activeModule;
    if (module == null) return;
    if (_stepIndex + 1 >= _activeSteps.length) {
      await _completeCurrentModule();
      return;
    }
    final gen = ++_generation;
    _direction = TutorialDirection.forward;
    _stepIndex += 1;
    _interactionCompleted = false;
    _statusMessage = null;
    _progress = _progress.copyWith(activeStepId: currentStep!.id);
    unawaited(_storage.save(_progress));
    await _navigateAndResolveCurrentStep(gen);
  }

  Future<void> previousStep() async {
    if (!_allowDebounce()) return;
    if (_activeModule == null || _stepIndex <= 0) return;
    final gen = ++_generation;
    _direction = TutorialDirection.backward;
    _stepIndex -= 1;
    _interactionCompleted = false;
    _statusMessage = null;
    _progress = _progress.copyWith(activeStepId: currentStep!.id);
    unawaited(_storage.save(_progress));
    await _navigateAndResolveCurrentStep(gen);
  }

  /// Handles Android system back while tutorial is active.
  Future<bool> handleBackPressed() async {
    if (!isActive) return false;
    if (_state == TutorialLifecycleState.interactiveModalOpen) {
      return false;
    }
    if (_state == TutorialLifecycleState.welcome) {
      await skipTutorial();
      return true;
    }
    if (_state == TutorialLifecycleState.completed) {
      await finishCompletion();
      return true;
    }
    if (_stepIndex > 0) {
      await previousStep();
      return true;
    }
    await exitTutorial();
    return true;
  }

  Future<void> _completeCurrentModule() async {
    final gen = ++_generation;
    _setState(TutorialLifecycleState.completing);
    final module = _activeModule;
    await _navDelegate?.popSubRoutes();
    if (gen != _generation) return;

    final completedSet = {..._progress.completedModules};
    if (module != null) {
      completedSet.add(module.id);
      if (module.featureKey != null) {
        completedSet.add(module.featureKey!);
      }
    }
    _progress = _progress.copyWith(
      initialized: true,
      completed:
          _progress.completed || module?.id == TutorialCatalog.essentialId,
      activeTutorialId: null,
      activeStepId: null,
      completedModules: completedSet.toList(),
    );
    await _storage.save(_progress);
    if (gen != _generation) return;

    _targetRect = null;
    _secondaryRects = const [];
    _setState(TutorialLifecycleState.completed);
  }

  /// Executes a tutorial-owned safe sandbox demonstration button (Chapter G / Chapter H).
  void performDemoAction(String actionId) {
    final step = currentStep;
    if (step == null) return;
    if (actionId == 'simulate_missed_call') {
      _sandbox.simulateMissedCall();
      _interactionCompleted = true;
      _statusMessage =
          step.demoAction?.completedLabel ??
          'Demo missed call recorded (no real message sent).';
      notifyListeners();
      unawaited(_navDelegate?.refreshSandboxData());
    } else if (actionId == 'simulate_callback') {
      _sandbox.simulateCallbackCancellation();
      _interactionCompleted = true;
      _statusMessage =
          step.demoAction?.completedLabel ??
          'Pending demo reply cancelled automatically.';
      notifyListeners();
      unawaited(_navDelegate?.refreshSandboxData());
    }
  }

  /// Re-measures active target geometry cleanly (e.g. after orientation/keyboard/resize).
  Future<void> refreshTargetGeometry() async {
    final step = currentStep;
    if (step == null || !isActive) return;
    if (_state == TutorialLifecycleState.interactiveModalOpen ||
        _state == TutorialLifecycleState.suspended) {
      return;
    }
    final gen = _generation;
    await _resolveTargetWithRetries(step, gen, allowScroll: false);
  }

  void handleAppLifecycleState(AppLifecycleState appState) {
    if (!isActive) return;
    if (appState == AppLifecycleState.paused ||
        appState == AppLifecycleState.inactive) {
      if (_state != TutorialLifecycleState.suspended &&
          _state != TutorialLifecycleState.interactiveModalOpen) {
        _setState(TutorialLifecycleState.suspended);
      }
    } else if (appState == AppLifecycleState.resumed &&
        _state == TutorialLifecycleState.suspended) {
      final step = currentStep;
      if (step != null) {
        _setState(
          step.actionKind == TutorialActionKind.readOnly
              ? TutorialLifecycleState.displayingInstruction
              : TutorialLifecycleState.awaitingInteraction,
        );
        unawaited(refreshTargetGeometry());
      }
    }
  }

  Future<void> _navigateAndResolveCurrentStep(int gen) async {
    final step = currentStep;
    if (step == null) return;
    _setState(TutorialLifecycleState.navigatingToTarget);

    if (step.id == 'callback_cancellation' || step.id == 'cb_banner') {
      _sandbox.ensurePendingCallbackCall();
      await _navDelegate?.refreshSandboxData();
      if (gen != _generation) return;
    }

    await _navDelegate?.openRoute(step.route, _sandbox);
    if (gen != _generation) return;

    await Future<void>.delayed(
      TutorialMotion.resolve(
        TutorialMotion.tabSwitchSettling,
        reduceMotion: _reduceMotion,
      ),
    );
    if (gen != _generation) return;

    _setState(TutorialLifecycleState.resolvingTarget);
    await _resolveTargetWithRetries(step, gen, allowScroll: true);
  }

  Future<void> _resolveTargetWithRetries(
    TutorialStep step,
    int gen, {
    required bool allowScroll,
  }) async {
    final overlayCtx = _overlayContext;
    if (overlayCtx == null || !overlayCtx.mounted) {
      _applyMissingTargetFallback(step);
      return;
    }

    final registry = TutorialTargetRegistry.instance;
    var didScroll = false;
    if (allowScroll) {
      // Wait 1-2 frames if route is still mounting before scrolling.
      for (var i = 0; i < TutorialMotion.maxTargetRetries; i++) {
        final ctx = _overlayContext;
        if (gen != _generation || ctx == null || !ctx.mounted) return;
        final probe = registry.resolve(
          step.targetId,
          overlayContext: ctx,
          padding: step.targetPadding,
        );
        if (probe != null) break;
        await Future<void>.delayed(TutorialMotion.targetRetryDelay);
      }
      final scrollCtx = _overlayContext;
      if (gen != _generation || scrollCtx == null || !scrollCtx.mounted) return;
      didScroll = await registry.ensureVisibleIfNeeded(
        step.targetId,
        overlayContext: scrollCtx,
        reduceMotion: _reduceMotion,
      );
      if (gen != _generation) return;
    }

    ResolvedTutorialTarget? resolved;
    Rect? prevRect;
    for (
      var attempt = 0;
      attempt < TutorialMotion.maxTargetRetries;
      attempt++
    ) {
      final resolveCtx = _overlayContext;
      if (gen != _generation || resolveCtx == null || !resolveCtx.mounted) {
        return;
      }
      final candidate = registry.resolve(
        step.targetId,
        overlayContext: resolveCtx,
        padding: step.targetPadding,
      );
      if (candidate != null) {
        resolved = candidate;
        final settled =
            !didScroll ||
            (prevRect != null &&
                (candidate.rect.top - prevRect.top).abs() < 0.5 &&
                (candidate.rect.left - prevRect.left).abs() < 0.5 &&
                (candidate.rect.width - prevRect.width).abs() < 0.5);
        if (settled) break;
        prevRect = candidate.rect;
      }
      await Future<void>.delayed(TutorialMotion.targetRetryDelay);
    }

    final finalCtx = _overlayContext;
    if (gen != _generation || finalCtx == null || !finalCtx.mounted) return;
    if (resolved == null) {
      _applyMissingTargetFallback(step);
      return;
    }

    final extras = <Rect>[];
    for (final secId in step.secondaryTargetIds) {
      final sec = registry.resolve(
        secId,
        overlayContext: finalCtx,
        padding: step.targetPadding,
      );
      if (sec != null) extras.add(sec.rect);
    }

    _targetRect = resolved.rect;
    _secondaryRects = extras;
    _targetMissingFallback = false;
    _setState(
      step.actionKind == TutorialActionKind.readOnly
          ? TutorialLifecycleState.displayingInstruction
          : TutorialLifecycleState.awaitingInteraction,
    );
  }

  void _applyMissingTargetFallback(TutorialStep step) {
    _targetRect = null;
    _secondaryRects = const [];
    _targetMissingFallback = true;
    _statusMessage = step.fallbackDescription;
    _setState(TutorialLifecycleState.displayingInstruction);
  }

  void _handleSandboxEvent() {
    final step = currentStep;
    final event = _sandbox.lastInteraction;
    if (step == null || event == null || !isActive) return;

    var matched = false;
    switch (step.actionKind) {
      case TutorialActionKind.toggleSwitch:
        matched = event.kind == 'toggleMaster' || event.kind == 'setSetting';
      case TutorialActionKind.editDefaultReply:
        matched =
            event.kind == 'setSetting' &&
            (event.detail?.startsWith('default_sms_message=') ?? false);
      case TutorialActionKind.pickOption:
        matched =
            event.kind == 'setPause' ||
            (event.kind == 'setSetting' &&
                (event.detail?.startsWith('default_delay_seconds=') ?? false));
      case TutorialActionKind.openLogDetail:
        matched = event.kind == 'openLogDetail';
      case TutorialActionKind.toggleCallbackDone:
        matched = event.kind == 'markCallbackDone';
      case TutorialActionKind.simulateRetry:
        matched = event.kind == 'retryOutbox';
      case TutorialActionKind.editRuleAndSimulate:
        matched = event.kind == 'saveRule' || event.kind == 'simulateRule';
      case TutorialActionKind.createSchedule:
        matched = event.kind == 'saveRule' || event.kind == 'toggleRule';
      case TutorialActionKind.addNumberFilter:
        matched = event.kind == 'addNumber' || event.kind == 'setSetting';
      case TutorialActionKind.createTemplate:
        matched = event.kind == 'saveTemplate';
      default:
        break;
    }

    if (matched) {
      _interactionCompleted = true;
      notifyListeners();
      if (step.autoAdvanceOnComplete && _activeModals.isEmpty) {
        _autoAdvanceTimer?.cancel();
        _autoAdvanceTimer = Timer(const Duration(milliseconds: 220), () {
          if (currentStep?.id == step.id && isActive && _activeModals.isEmpty) {
            unawaited(_advanceStep(bypassDebounce: true));
          }
        });
      }
    }
  }

  void _onModalPushed(Route<dynamic> route) {
    if (!isActive) return;
    _activeModals.add(route);
    final step = currentStep;
    if (step != null && step.suspendDuringModal) {
      if (_state != TutorialLifecycleState.interactiveModalOpen) {
        _setState(TutorialLifecycleState.interactiveModalOpen);
      }
    }
  }

  void _onModalPopped(Route<dynamic> route) {
    _activeModals.remove(route);
    if (!isActive) return;
    if (_activeModals.isEmpty &&
        _state == TutorialLifecycleState.interactiveModalOpen) {
      final step = currentStep;
      if (step != null) {
        if (step.autoAdvanceOnComplete && _interactionCompleted) {
          unawaited(_advanceStep(bypassDebounce: true));
        } else {
          _setState(
            step.actionKind == TutorialActionKind.readOnly
                ? TutorialLifecycleState.displayingInstruction
                : TutorialLifecycleState.awaitingInteraction,
          );
          unawaited(refreshTargetGeometry());
        }
      }
    }
  }

  void _onPagePushed(Route<dynamic> route) {
    if (!isActive) return;
    final step = currentStep;
    if (step != null &&
        step.id == 'call_details_row' &&
        step.actionKind == TutorialActionKind.openLogDetail) {
      // Allow call_details_row -> call_details_inspect transition automatically when user opens DetailPage.
      unawaited(_advanceStep(bypassDebounce: true));
    }
  }

  Future<void> markFeatureSeen(String featureKey) async {
    if (_progress.seenFeatures.contains(featureKey)) return;
    _progress = _progress.copyWith(
      initialized: true,
      seenFeatures: [..._progress.seenFeatures, featureKey],
    );
    await _storage.save(_progress);
    notifyListeners();
  }

  Future<void> setContextualTipsEnabled(bool enabled) async {
    _progress = _progress.copyWith(
      initialized: true,
      contextualTipsEnabled: enabled,
    );
    await _storage.save(_progress);
    notifyListeners();
  }

  Future<void> resetTutorialProgress() async {
    await _storage.reset();
    _progress = const TutorialProgress(
      initialized: false,
      storageAvailable: true,
    );
    notifyListeners();
  }

  bool get _reduceMotion {
    final ctx = _overlayContext;
    if (ctx == null || !ctx.mounted) return false;
    return MediaQuery.maybeDisableAnimationsOf(ctx) ?? false;
  }

  bool _allowDebounce() {
    if (_stepNavCooldown) return false;
    _stepNavCooldown = true;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      TutorialMotion.stepDebounce,
      () => _stepNavCooldown = false,
    );
    return true;
  }

  Future<void> _teardownSandbox() async {
    _autoAdvanceTimer?.cancel();
    _activeModals.clear();
    await _navDelegate?.popSubRoutes();
    Native.setTutorialBackend(null);
    await _navDelegate?.onSandboxDeactivated();
  }

  void _setState(TutorialLifecycleState next) {
    if (_state == next) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _autoAdvanceTimer?.cancel();
    _sandbox.removeListener(_handleSandboxEvent);
    _sandbox.dispose();
    super.dispose();
  }
}

class _TutorialNavigatorObserver extends NavigatorObserver {
  _TutorialNavigatorObserver(this.controller);

  final TutorialController controller;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      controller._onModalPushed(route);
    } else if (route is PageRoute) {
      controller._onPagePushed(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      controller._onModalPopped(route);
    }
  }
}
