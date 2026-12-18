import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart';
import '../../widgets.dart';
import 'tutorial_controller.dart';
import 'tutorial_models.dart';
import 'tutorial_motion.dart';
import 'tutorial_spotlight_painter.dart';

/// Inherited accessor exposing [TutorialController] cleanly without tight page coupling.
class TutorialScope extends InheritedNotifier<TutorialController> {
  const TutorialScope({
    super.key,
    required TutorialController super.notifier,
    required super.child,
  });

  static TutorialController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TutorialScope>()!.notifier!;

  static TutorialController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TutorialScope>()?.notifier;
}

/// Persistent overlay mounted above ReplyX's root navigator (`ValueKey('replyx_tutorial_spotlight')`).
///
/// Renders zero widgets and runs zero animations when [TutorialController.isOverlayVisible] is false.
class TutorialOverlayHost extends StatefulWidget {
  const TutorialOverlayHost({super.key, required this.controller});

  final TutorialController controller;

  @override
  State<TutorialOverlayHost> createState() => _TutorialOverlayHostState();
}

class _TutorialOverlayHostState extends State<TutorialOverlayHost>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (widget.controller.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.refreshTargetGeometry();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.controller.handleAppLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.attachOverlayContext(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.controller.attachOverlayContext(context);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        if (!ctrl.isOverlayVisible) {
          if (ctrl.isSandboxMounted &&
              ctrl.state == TutorialLifecycleState.interactiveModalOpen) {
            return const _PracticeModePill();
          }
          return const SizedBox.shrink();
        }
        if (ctrl.state == TutorialLifecycleState.welcome) {
          return _TutorialModalCard(
            key: const ValueKey('replyx_tutorial_welcome'),
            title: 'Stay responsive.',
            description:
                "ReplyX automatically replies to missed calls when you're unavailable. Take a quick tour to see how it works.",
            badgeText:
                "You're in practice mode. No real messages will be sent.",
            primaryLabel: 'Start tutorial',
            secondaryLabel: 'Skip for now',
            onPrimary: ctrl.startEssentialWalkthrough,
            onSecondary: ctrl.skipTutorial,
          );
        }
        if (ctrl.state == TutorialLifecycleState.completed) {
          return _TutorialModalCard(
            key: const ValueKey('replyx_tutorial_complete'),
            title: "You're ready.",
            description:
                'You now know how to configure replies, manage automation, and review missed calls.',
            badgeText:
                'Practice data was discarded. Live automation settings stay unchanged.',
            primaryLabel: 'Continue to ReplyX',
            secondaryLabel: 'Replay tutorial',
            onPrimary: ctrl.finishCompletion,
            onSecondary: ctrl.startEssentialWalkthrough,
          );
        }
        return _ActiveSpotlightOverlay(
          key: const ValueKey('replyx_tutorial_spotlight'),
          controller: ctrl,
        );
      },
    );
  }
}

class _PracticeModePill extends StatelessWidget {
  const _PracticeModePill();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    return Align(
      alignment: Alignment.topCenter,
      child: IgnorePointer(
        child: Padding(
          padding: EdgeInsets.only(top: topInset + 6),
          child: Semantics(
            label: 'Practice mode active. No real messages will be sent.',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: colors.border, width: 0.8),
              ),
              child: Text(
                'Practice mode · No real messages sent',
                style: AppText.caption.copyWith(
                  color: colors.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveSpotlightOverlay extends StatefulWidget {
  const _ActiveSpotlightOverlay({super.key, required this.controller});

  final TutorialController controller;

  @override
  State<_ActiveSpotlightOverlay> createState() =>
      _ActiveSpotlightOverlayState();
}

class _ActiveSpotlightOverlayState extends State<_ActiveSpotlightOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _morphController;
  late final AnimationController _emphasisController;

  Rect? _fromRect;
  Rect? _toRect;
  double _fromRadius = 12.0;
  double _toRadius = 12.0;
  String? _lastEmphasisStepId;
  String? _lastMorphStepId;
  int _emphasisCycleCount = 0;

  final RectTween _rectTween = RectTween();
  bool _didInitDependencies = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _morphController = AnimationController(
      vsync: this,
      duration: TutorialMotion.spotlightMorph,
    );
    _emphasisController = AnimationController(
      vsync: this,
      duration: TutorialMotion.emphasisUp,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_didInitDependencies) {
      _didInitDependencies = true;
      _syncTargetGeometry(animate: false);
    }
  }

  @override
  void didUpdateWidget(_ActiveSpotlightOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTargetGeometry(animate: true);
  }

  void _syncTargetGeometry({required bool animate}) {
    final ctrl = widget.controller;
    final step = ctrl.currentStep;
    final nextRect = ctrl.targetRect;
    final nextRadius = step?.borderRadius ?? 12.0;
    final reduceMotion = _reduceMotion;
    final stepChanged = step != null && step.id != _lastMorphStepId;
    final rectChanged = nextRect != _toRect || nextRadius != _toRadius;

    if (rectChanged || stepChanged) {
      final curAnimatedRect =
          _rectTween.evaluate(_morphController) ?? _toRect ?? nextRect;
      _fromRect = rectChanged ? curAnimatedRect : nextRect;
      _toRect = nextRect;
      _fromRadius = rectChanged ? _toRadius : nextRadius;
      _toRadius = nextRadius;
      _rectTween.begin = _fromRect;
      _rectTween.end = _toRect;
      if (step != null) {
        _lastMorphStepId = step.id;
      }

      if (!animate || reduceMotion) {
        _morphController.value = 1.0;
      } else if (rectChanged || stepChanged) {
        _morphController.duration = TutorialMotion.spotlightMorph;
        _morphController.forward(from: 0.0);
      }
    }

    if (step != null && step.id != _lastEmphasisStepId) {
      _lastEmphasisStepId = step.id;
      _emphasisCycleCount = 0;
      _emphasisController.stop();
      _emphasisController.value = 0.0;
      if (!reduceMotion &&
          step.actionKind != TutorialActionKind.readOnly &&
          nextRect != null) {
        _startFiniteEmphasis();
      }
    }
  }

  void _startFiniteEmphasis() {
    if (!mounted || _emphasisCycleCount >= TutorialMotion.maxEmphasisCycles) {
      return;
    }
    _emphasisCycleCount++;
    _emphasisController.forward(from: 0.0).then((_) {
      if (!mounted) return;
      _emphasisController.reverse().then((_) {
        if (mounted && _emphasisCycleCount < TutorialMotion.maxEmphasisCycles) {
          _startFiniteEmphasis();
        }
      });
    });
  }

  @override
  void dispose() {
    _morphController.dispose();
    _emphasisController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final step = ctrl.currentStep;
    if (step == null) return const SizedBox.shrink();

    final colors = AppColors.of(context);
    final media = MediaQuery.of(context);
    final reduceMotion = media.disableAnimations;
    final safeTop = media.padding.top + 8.0;
    final keyboardOpen = media.viewInsets.bottom > media.padding.bottom + 50.0;
    final safeBottom = keyboardOpen
        ? media.viewInsets.bottom + 10.0
        : media.padding.bottom + 56.0;

    final settledTarget = _toRect;
    final obstacleRects = <Rect>[?settledTarget, ...ctrl.secondaryRects];
    final obstacleBounds = _unionRects(obstacleRects);

    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final scrimColor = isDark
        ? const Color(0xBD000000)
        : const Color(0xA6000000);

    return _TutorialPointerGate(
      allowedRects: obstacleRects,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  _morphController,
                  _emphasisController,
                ]),
                builder: (context, _) {
                  final curvedT = reduceMotion
                      ? 1.0
                      : TutorialMotion.spotlightMorphCurve.transform(
                          _morphController.value,
                        );
                  final animatedRect = (_fromRect != null && _toRect != null)
                      ? Rect.lerp(_fromRect, _toRect, curvedT)
                      : _toRect;
                  final animatedRadius =
                      _fromRadius + (_toRadius - _fromRadius) * curvedT;
                  final cutouts = <Rect>[?animatedRect, ...ctrl.secondaryRects];
                  return CustomPaint(
                    painter: TutorialSpotlightPainter(
                      cutouts: cutouts,
                      borderRadius: animatedRadius,
                      shape: step.shape,
                      scrimColor: scrimColor,
                      borderColor: colors.tint,
                      emphasis: _emphasisController.value,
                    ),
                  );
                },
              ),
            ),
          ),
          _TutorialCardStage(
            safeTop: safeTop,
            safeBottom: safeBottom,
            obstacleBounds: obstacleBounds,
            stepIdentity: '${step.id}:${settledTarget != null}',
            morphAnimation: _morphController,
            reduceMotion: reduceMotion,
            banner: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: colors.border, width: 0.8),
              ),
              child: Text(
                media.size.width < 340 || media.textScaler.scale(1.0) >= 1.5
                    ? 'Practice mode'
                    : 'Practice mode · No real messages sent',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  color: colors.secondaryLabel,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            card: _InstructionCard(
              controller: ctrl,
              step: step,
              reduceMotion: reduceMotion,
            ),
          ),
        ],
      ),
    );
  }

  static Rect? _unionRects(List<Rect> rects) {
    if (rects.isEmpty) return null;
    var acc = rects.first;
    for (var i = 1; i < rects.length; i++) {
      acc = acc.expandToInclude(rects[i]);
    }
    return acc;
  }
}

class _TutorialStageParentData extends ContainerBoxParentData<RenderBox> {}

/// Single-pass synchronous layout + synchronized paint-offset transition stage for the
/// top practice banner and collision-free tutorial explanation card.
class _TutorialCardStage extends MultiChildRenderObjectWidget {
  _TutorialCardStage({
    required this.safeTop,
    required this.safeBottom,
    required this.obstacleBounds,
    required this.stepIdentity,
    required this.morphAnimation,
    required this.reduceMotion,
    required Widget banner,
    required Widget card,
  }) : super(children: [banner, card]);

  final double safeTop;
  final double safeBottom;
  final Rect? obstacleBounds;
  final String stepIdentity;
  final Animation<double> morphAnimation;
  final bool reduceMotion;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTutorialCardStage(
        safeTop: safeTop,
        safeBottom: safeBottom,
        obstacleBounds: obstacleBounds,
        stepIdentity: stepIdentity,
        morphAnimation: morphAnimation,
        reduceMotion: reduceMotion,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTutorialCardStage renderObject,
  ) {
    renderObject
      ..safeTop = safeTop
      ..safeBottom = safeBottom
      ..obstacleBounds = obstacleBounds
      ..stepIdentity = stepIdentity
      ..morphAnimation = morphAnimation
      ..reduceMotion = reduceMotion;
  }
}

class _RenderTutorialCardStage extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TutorialStageParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TutorialStageParentData> {
  _RenderTutorialCardStage({
    required double safeTop,
    required double safeBottom,
    required Rect? obstacleBounds,
    required String stepIdentity,
    required Animation<double> morphAnimation,
    required bool reduceMotion,
  }) : _safeTop = safeTop,
       _safeBottom = safeBottom,
       _obstacleBounds = obstacleBounds,
       _stepIdentity = stepIdentity,
       _morphAnimation = morphAnimation,
       _reduceMotion = reduceMotion;

  double _safeTop;
  double _safeBottom;
  Rect? _obstacleBounds;
  String _stepIdentity;
  Animation<double> _morphAnimation;
  bool _reduceMotion;

  String? _lastStepIdentity;
  Offset _fromOffset = Offset.zero;
  Offset _toOffset = Offset.zero;
  Offset? _lastPaintedOffset;

  set safeTop(double v) {
    if (_safeTop == v) return;
    _safeTop = v;
    markNeedsLayout();
  }

  set safeBottom(double v) {
    if (_safeBottom == v) return;
    _safeBottom = v;
    markNeedsLayout();
  }

  set obstacleBounds(Rect? v) {
    if (_obstacleBounds == v) return;
    _obstacleBounds = v;
    markNeedsLayout();
  }

  set stepIdentity(String v) {
    if (_stepIdentity == v) return;
    _stepIdentity = v;
    markNeedsLayout();
  }

  set morphAnimation(Animation<double> v) {
    if (_morphAnimation == v) return;
    if (attached) {
      _morphAnimation.removeListener(_onMorphTick);
      v.addListener(_onMorphTick);
    }
    _morphAnimation = v;
    markNeedsPaint();
  }

  set reduceMotion(bool v) {
    if (_reduceMotion == v) return;
    _reduceMotion = v;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _morphAnimation.addListener(_onMorphTick);
  }

  @override
  void detach() {
    _morphAnimation.removeListener(_onMorphTick);
    super.detach();
  }

  void _onMorphTick() {
    markNeedsPaint();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TutorialStageParentData) {
      child.parentData = _TutorialStageParentData();
    }
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final bannerChild = firstChild;
    final cardChild = lastChild;
    if (bannerChild == null || cardChild == null || bannerChild == cardChild) {
      return;
    }

    // 1. Measure actual practice pill height (adapts cleanly to 100%-200% text scaling).
    bannerChild.layout(
      BoxConstraints(
        maxWidth: math.max(120.0, size.width - 32.0),
        maxHeight: size.height,
      ),
      parentUsesSize: true,
    );
    final bannerData = bannerChild.parentData! as _TutorialStageParentData;
    bannerData.offset = Offset(
      math.max(16.0, (size.width - bannerChild.size.width) * 0.5),
      _safeTop,
    );

    const gap = 14.0;
    const minScrollableCardHeight = 148.0;
    final topBoundary = _safeTop + bannerChild.size.height + 10.0;
    final bottomBoundary = math.max(
      topBoundary + 120.0,
      size.height - _safeBottom,
    );
    final usableHeight = math.max(120.0, bottomBoundary - topBoundary);
    final preferredWidth = math.min(440.0, math.max(200.0, size.width - 32.0));

    // 2. Measure content-driven natural height cleanly in one pass.
    cardChild.layout(
      BoxConstraints(
        minWidth: preferredWidth,
        maxWidth: preferredWidth,
        minHeight: 0.0,
        maxHeight: usableHeight,
      ),
      parentUsesSize: true,
    );

    final destOffset = _resolveDestinationOffset(
      cardChild: cardChild,
      preferredWidth: preferredWidth,
      topBoundary: topBoundary,
      bottomBoundary: bottomBoundary,
      usableHeight: usableHeight,
      gap: gap,
      minScrollableCardHeight: minScrollableCardHeight,
    );

    final stepChanged = _lastStepIdentity != _stepIdentity;
    if (_lastStepIdentity == null) {
      _fromOffset = destOffset;
      _toOffset = destOffset;
      _lastStepIdentity = _stepIdentity;
    } else if (stepChanged) {
      _fromOffset = _lastPaintedOffset ?? _toOffset;
      _toOffset = destOffset;
      _lastStepIdentity = _stepIdentity;
    } else if (_morphAnimation.isAnimating && !_reduceMotion) {
      _toOffset = destOffset;
    } else {
      _fromOffset = destOffset;
      _toOffset = destOffset;
    }

    _syncCardOffset();
  }

  Offset _resolveDestinationOffset({
    required RenderBox cardChild,
    required double preferredWidth,
    required double topBoundary,
    required double bottomBoundary,
    required double usableHeight,
    required double gap,
    required double minScrollableCardHeight,
  }) {
    final obstacle = _obstacleBounds;
    final maxLeft = math.max(16.0, size.width - cardChild.size.width - 16.0);
    final centeredLeft = ((size.width - cardChild.size.width) * 0.5).clamp(
      16.0,
      maxLeft,
    );

    if (obstacle == null) {
      final top =
          topBoundary +
          math.max(0.0, (usableHeight - cardChild.size.height) * 0.5);
      return Offset(centeredLeft, top);
    }

    final spaceBelow = bottomBoundary - (obstacle.bottom + gap);
    final spaceAbove = (obstacle.top - gap) - topBoundary;

    // Priority 1: Full card comfortably below highlighted target(s).
    if (spaceBelow >= cardChild.size.height) {
      return Offset(centeredLeft, obstacle.bottom + gap);
    }
    // Priority 2: Full card comfortably above highlighted target(s).
    if (spaceAbove >= cardChild.size.height) {
      return Offset(centeredLeft, obstacle.top - gap - cardChild.size.height);
    }

    // Priority 3: On wide / landscape viewports, try side-by-side placement if free horizontal margin >= 260px.
    final spaceLeft = (obstacle.left - gap) - 16.0;
    final spaceRight = (size.width - 16.0) - (obstacle.right + gap);
    final bestSideSpace = math.max(spaceLeft, spaceRight);
    if (size.width >= 560.0 && bestSideSpace >= 260.0) {
      final sideWidth = math.min(400.0, bestSideSpace);
      cardChild.layout(
        BoxConstraints(
          minWidth: sideWidth,
          maxWidth: sideWidth,
          minHeight: 0.0,
          maxHeight: usableHeight,
        ),
        parentUsesSize: true,
      );
      final useRight = spaceRight >= spaceLeft;
      final left = useRight
          ? obstacle.right + gap
          : obstacle.left - gap - cardChild.size.width;
      final maxTop = math.max(
        topBoundary,
        bottomBoundary - cardChild.size.height,
      );
      final top = (obstacle.center.dy - cardChild.size.height * 0.5).clamp(
        topBoundary,
        maxTop,
      );
      return Offset(
        left.clamp(16.0, math.max(16.0, size.width - sideWidth - 16.0)),
        top,
      );
    }

    // Priority 4: Neither above nor below fits the unconstrained card — constrain to
    // the roomier vertical region so its explanation body scrolls with ZERO target overlap.
    final bestVertical = math.max(spaceBelow, spaceAbove);
    if (bestVertical >= minScrollableCardHeight) {
      final useBelow = spaceBelow >= spaceAbove;
      final regionHeight = useBelow ? spaceBelow : spaceAbove;
      cardChild.layout(
        BoxConstraints(
          minWidth: preferredWidth,
          maxWidth: preferredWidth,
          minHeight: 0.0,
          maxHeight: regionHeight,
        ),
        parentUsesSize: true,
      );
      final constrainedTop = useBelow
          ? obstacle.bottom + gap
          : obstacle.top - gap - cardChild.size.height;
      final maxTop = math.max(
        topBoundary,
        bottomBoundary - cardChild.size.height,
      );
      return Offset(centeredLeft, constrainedTop.clamp(topBoundary, maxTop));
    }

    // Priority 5: Extreme mega-target consuming most of a tiny/zoomed viewport —
    // keep the card fully onscreen with accessible navigation controls at top/bottom edge.
    final dockBottom = spaceBelow >= spaceAbove;
    final dockedTop = dockBottom
        ? math.max(topBoundary, bottomBoundary - cardChild.size.height)
        : topBoundary;
    return Offset(centeredLeft, dockedTop);
  }

  Offset _syncCardOffset() {
    final cardChild = lastChild;
    if (cardChild == null) return Offset.zero;
    final curvedT = _reduceMotion
        ? 1.0
        : TutorialMotion.spotlightMorphCurve.transform(_morphAnimation.value);
    final current = Offset.lerp(_fromOffset, _toOffset, curvedT) ?? _toOffset;
    final cardData = cardChild.parentData! as _TutorialStageParentData;
    cardData.offset = current;
    _lastPaintedOffset = current;
    return current;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    _syncCardOffset();
    return defaultHitTestChildren(result, position: position);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _syncCardOffset();
    defaultPaint(context, offset);
  }
}

class _InstructionCard extends StatelessWidget {
  const _InstructionCard({
    required this.controller,
    required this.step,
    required this.reduceMotion,
  });

  final TutorialController controller;
  final TutorialStep step;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final total = controller.activeSteps.length;
    final current = controller.stepIndex + 1;
    final progress = total == 0 ? 0.0 : current / total;
    final demo = step.demoAction;
    final feedback = controller.statusMessage;
    final explanationText =
        controller.targetMissingFallback && step.fallbackDescription != null
        ? step.fallbackDescription!
        : step.description;

    return Semantics(
      container: true,
      liveRegion: true,
      label:
          'Tutorial step $current of $total: ${step.title}. $explanationText',
      child: Container(
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(AppRadius.sheet),
          border: Border.all(color: colors.border, width: 1.0),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.page,
          14,
          AppSpace.page,
          14,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Pinned Step Indicator + Progress Bar (never scrolls offscreen)
            AnimatedSwitcher(
              duration: TutorialMotion.resolve(
                TutorialMotion.stepCounter,
                reduceMotion: reduceMotion,
              ),
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previousChildren, ?currentChild],
              ),
              child: Text(
                'STEP $current OF $total',
                key: ValueKey('step_counter_${current}_$total'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.numeric(
                  AppText.sectionHeader,
                ).copyWith(color: colors.secondaryLabel),
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  children: [
                    Container(height: 3, color: colors.fill),
                    AnimatedContainer(
                      duration: TutorialMotion.resolve(
                        TutorialMotion.progressIndicator,
                        reduceMotion: reduceMotion,
                      ),
                      curve: TutorialMotion.progressIndicatorCurve,
                      height: 3,
                      width: constraints.maxWidth * progress,
                      color: colors.tint,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // 2. Scrollable Title, Explanation, Interaction Cue & Feedback
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                child: AnimatedSize(
                  duration: TutorialMotion.resolve(
                    TutorialMotion.instructionCrossfade,
                    reduceMotion: reduceMotion,
                  ),
                  curve: TutorialMotion.instructionInCurve,
                  alignment: Alignment.topLeft,
                  child: AnimatedSwitcher(
                    duration: TutorialMotion.resolve(
                      TutorialMotion.instructionCrossfade,
                      reduceMotion: reduceMotion,
                    ),
                    switchInCurve: TutorialMotion.instructionInCurve,
                    switchOutCurve: TutorialMotion.instructionOutCurve,
                    layoutBuilder: (currentChild, previousChildren) => Stack(
                      alignment: Alignment.topLeft,
                      children: [...previousChildren, ?currentChild],
                    ),
                    child: Column(
                      key: ValueKey(
                        '${step.id}_${controller.interactionCompleted}_${controller.targetMissingFallback}_$feedback',
                      ),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          step.title,
                          style: AppText.headline.copyWith(color: colors.label),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          explanationText,
                          style: AppText.callout.copyWith(
                            color: colors.secondaryLabel,
                          ),
                        ),
                        if (step.interactionHint != null &&
                            !controller.interactionCompleted) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: colors.fill,
                              borderRadius: BorderRadius.circular(
                                AppRadius.chip,
                              ),
                              border: Border.all(
                                color: colors.border,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              step.interactionHint!,
                              style: AppText.footnote.copyWith(
                                color: colors.label,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                        if (feedback != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            feedback,
                            style: AppText.footnote.copyWith(
                              color: colors.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (demo != null) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 42),
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  color: colors.fill,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  onPressed: () => controller.performDemoAction(demo.id),
                  child: Text(
                    demo.label,
                    textAlign: TextAlign.center,
                    style: AppText.subhead.copyWith(
                      color: colors.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            // 3. Pinned Navigation Footer (always visible & accessible)
            _InstructionFooter(
              controller: controller,
              isFinalStep: current == total,
            ),
          ],
        ),
      ),
    );
  }
}

class _InstructionFooter extends StatelessWidget {
  const _InstructionFooter({
    required this.controller,
    required this.isFinalStep,
  });

  final TutorialController controller;
  final bool isFinalStep;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final showBack = controller.stepIndex > 0;

    final skipButton = Semantics(
      button: true,
      label: 'Skip tutorial',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 40),
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          minimumSize: const Size(48, 40),
          onPressed: controller.skipTutorial,
          child: Text(
            'Skip',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.subhead.copyWith(
              color: colors.secondaryLabel,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );

    final backButton = showBack
        ? Semantics(
            button: true,
            label: 'Previous step',
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 70, minHeight: 40),
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                minimumSize: const Size(70, 40),
                color: colors.fill,
                borderRadius: BorderRadius.circular(AppRadius.control),
                onPressed: controller.previousStep,
                child: Text(
                  'Back',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.subhead.copyWith(
                    color: colors.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          )
        : null;

    final primaryButton = Semantics(
      button: true,
      label: isFinalStep ? 'Finish tutorial' : 'Next step',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 88, minHeight: 40),
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          minimumSize: const Size(88, 40),
          color: colors.tint,
          borderRadius: BorderRadius.circular(AppRadius.control),
          onPressed: controller.nextStep,
          child: Text(
            isFinalStep ? 'Finish' : 'Next',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.subhead.copyWith(
              color: colors.onTint,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        // On cramped viewports or large text scaling, use clean wrap alignment so buttons never clip.
        final tight = constraints.maxWidth < 290 || textScale >= 1.5;
        if (tight) {
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              skipButton,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (backButton != null) ...[
                    backButton,
                    const SizedBox(width: 8),
                  ],
                  primaryButton,
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            skipButton,
            const Spacer(),
            if (backButton != null) ...[backButton, const SizedBox(width: 8)],
            primaryButton,
          ],
        );
      },
    );
  }
}

class _TutorialModalCard extends StatelessWidget {
  const _TutorialModalCard({
    super.key,
    required this.title,
    required this.description,
    required this.badgeText,
    required this.primaryLabel,
    required this.secondaryLabel,
    required this.onPrimary,
    required this.onSecondary,
  });

  final String title;
  final String description;
  final String badgeText;
  final String primaryLabel;
  final String secondaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final media = MediaQuery.of(context);
    final maxWidth = math.min(420.0, media.size.width - 32.0);
    final maxHeight = media.size.height - media.padding.vertical - 48.0;

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: ColoredBox(
        color: isDark ? const Color(0xC2000000) : const Color(0xAD000000),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: math.max(220.0, maxHeight),
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppRadius.sheet),
                  border: Border.all(color: colors.border, width: 1.0),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        title,
                        style: AppText.title.copyWith(color: colors.label),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        description,
                        style: AppText.body.copyWith(
                          color: colors.secondaryLabel,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colors.fill,
                          borderRadius: BorderRadius.circular(
                            AppRadius.control,
                          ),
                        ),
                        child: Text(
                          badgeText,
                          style: AppText.footnote.copyWith(
                            color: colors.label,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      PrimaryButton(label: primaryLabel, onPressed: onPrimary),
                      const SizedBox(height: 8),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        onPressed: onSecondary,
                        child: Text(
                          secondaryLabel,
                          style: AppText.subhead.copyWith(
                            color: colors.secondaryLabel,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Selective pointer gate passing taps through to the app ONLY inside highlighted
/// target cutout rectangles, while keeping overlay cards interactive and blocking
/// accidental background taps on dimmed areas.
class _TutorialPointerGate extends SingleChildRenderObjectWidget {
  const _TutorialPointerGate({
    required this.allowedRects,
    required super.child,
  });

  final List<Rect> allowedRects;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTutorialPointerGate(allowedRects);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTutorialPointerGate renderObject,
  ) {
    renderObject.allowedRects = allowedRects;
  }
}

class _RenderTutorialPointerGate extends RenderProxyBox {
  _RenderTutorialPointerGate(this._allowedRects);

  List<Rect> _allowedRects;
  set allowedRects(List<Rect> value) {
    _allowedRects = value;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final hitChild = child?.hitTest(result, position: position) ?? false;
    if (hitChild) return true;
    // Allow touches inside highlighted target cutouts to reach the underlying page,
    // while absorbing all touches outside cutouts to block accidental navigation.
    for (final rect in _allowedRects) {
      if (rect.contains(position)) {
        return false;
      }
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}
