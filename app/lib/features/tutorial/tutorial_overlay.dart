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
  int _emphasisCycleCount = 0;

  final GlobalKey _cardKey = GlobalKey();
  final GlobalKey _bannerKey = GlobalKey();
  final RectTween _rectTween = RectTween();
  Size _measuredCardSize = const Size(340, 210);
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureOverlays());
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureOverlays());
  }

  void _measureOverlays() {
    if (!mounted) return;
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize && box.size != _measuredCardSize) {
      setState(() => _measuredCardSize = box.size);
    }
  }

  void _syncTargetGeometry({required bool animate}) {
    final ctrl = widget.controller;
    final step = ctrl.currentStep;
    final nextRect = ctrl.targetRect;
    final nextRadius = step?.borderRadius ?? 12.0;
    final reduceMotion = _reduceMotion;

    if (nextRect != _toRect || nextRadius != _toRadius) {
      final curAnimatedRect =
          _rectTween.evaluate(_morphController) ?? _toRect ?? nextRect;
      _fromRect = curAnimatedRect;
      _toRect = nextRect;
      _fromRadius = _toRadius;
      _toRadius = nextRadius;
      _rectTween.begin = _fromRect;
      _rectTween.end = _toRect;

      if (!animate || reduceMotion || _fromRect == null || _toRect == null) {
        _morphController.value = 1.0;
      } else {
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
    final screenSize = media.size;
    final safeTop = media.padding.top + 8;
    final safeBottom =
        math.max(media.padding.bottom, media.viewInsets.bottom) + 64;

    final settledTarget = _toRect;
    final cardMaxWidth = math.min(440.0, screenSize.width - 32.0);
    final placement = _computeCardPlacement(
      screenSize: screenSize,
      safeTop: safeTop,
      safeBottom: safeBottom,
      target: settledTarget,
      cardHeight: _measuredCardSize.height,
      cardWidth: cardMaxWidth,
    );

    final primaryCutouts = <Rect>[?settledTarget, ...ctrl.secondaryRects];

    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final scrimColor = isDark
        ? const Color(0xBD000000)
        : const Color(0xA6000000);

    return _TutorialPointerGate(
      allowedRects: primaryCutouts,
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
          // Practice banner top-aligned outside the card
          Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: EdgeInsets.only(top: safeTop),
              child: Container(
                key: _bannerKey,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  border: Border.all(color: colors.border, width: 0.8),
                ),
                child: Text(
                  'Practice mode · No real messages sent',
                  style: AppText.caption.copyWith(
                    color: colors.secondaryLabel,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          // Synchronized destination-based instruction card (never chases intermediate morph rects)
          AnimatedPositioned(
            duration: TutorialMotion.resolve(
              TutorialMotion.cardReposition,
              reduceMotion: reduceMotion,
            ),
            curve: TutorialMotion.cardRepositionCurve,
            left: placement.left,
            top: placement.top,
            width: cardMaxWidth,
            child: _InstructionCard(
              key: _cardKey,
              controller: ctrl,
              step: step,
              maxHeight: placement.maxHeight,
              reduceMotion: reduceMotion,
            ),
          ),
        ],
      ),
    );
  }

  ({double left, double top, double maxHeight}) _computeCardPlacement({
    required Size screenSize,
    required double safeTop,
    required double safeBottom,
    required Rect? target,
    required double cardHeight,
    required double cardWidth,
  }) {
    const gap = 12.0;
    final topBoundary = safeTop + 34.0; // leave room for practice pill
    final bottomBoundary = screenSize.height - safeBottom;
    final usableHeight = math.max(180.0, bottomBoundary - topBoundary);
    final left = (screenSize.width - cardWidth) * 0.5;
    final effectiveHeight = math.min(cardHeight, usableHeight);

    if (target == null) {
      final centeredTop =
          topBoundary + math.max(0.0, (usableHeight - effectiveHeight) * 0.5);
      return (left: left, top: centeredTop, maxHeight: usableHeight);
    }

    final spaceBelow = bottomBoundary - (target.bottom + gap);
    final spaceAbove = (target.top - gap) - topBoundary;

    if (spaceBelow >= effectiveHeight) {
      return (left: left, top: target.bottom + gap, maxHeight: spaceBelow);
    }
    if (spaceAbove >= effectiveHeight) {
      return (
        left: left,
        top: target.top - gap - effectiveHeight,
        maxHeight: spaceAbove,
      );
    }

    if (spaceBelow >= spaceAbove) {
      final top = math.max(topBoundary, bottomBoundary - effectiveHeight);
      return (left: left, top: top, maxHeight: usableHeight);
    }
    return (left: left, top: topBoundary, maxHeight: usableHeight);
  }
}

class _InstructionCard extends StatelessWidget {
  const _InstructionCard({
    super.key,
    required this.controller,
    required this.step,
    required this.maxHeight,
    required this.reduceMotion,
  });

  final TutorialController controller;
  final TutorialStep step;
  final double maxHeight;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final total = controller.activeSteps.length;
    final current = controller.stepIndex + 1;
    final progress = total == 0 ? 0.0 : current / total;
    final demo = step.demoAction;
    final feedback = controller.statusMessage;

    return Semantics(
      container: true,
      liveRegion: true,
      label:
          'Tutorial step $current of $total: ${step.title}. ${step.description}',
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            border: Border.all(color: colors.border, width: 1.0),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.page),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: TutorialMotion.resolve(
                          TutorialMotion.stepCounter,
                          reduceMotion: reduceMotion,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'STEP $current OF $total',
                            key: ValueKey('step_counter_${current}_$total'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.sectionHeader.copyWith(
                              color: colors.secondaryLabel,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      onPressed: controller.skipTutorial,
                      child: Text(
                        'Skip',
                        style: AppText.footnote.copyWith(
                          color: colors.secondaryLabel,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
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
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: TutorialMotion.resolve(
                    TutorialMotion.instructionCrossfade,
                    reduceMotion: reduceMotion,
                  ),
                  switchInCurve: TutorialMotion.instructionInCurve,
                  switchOutCurve: TutorialMotion.instructionOutCurve,
                  child: Column(
                    key: ValueKey(step.id),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.title,
                        style: AppText.headline.copyWith(color: colors.label),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        controller.targetMissingFallback &&
                                step.fallbackDescription != null
                            ? step.fallbackDescription!
                            : step.description,
                        style: AppText.callout.copyWith(
                          color: colors.secondaryLabel,
                        ),
                      ),
                      if (step.interactionHint != null &&
                          !controller.interactionCompleted) ...[
                        const SizedBox(height: 8),
                        Text(
                          step.interactionHint!,
                          style: AppText.footnote.copyWith(
                            color: colors.label,
                            fontWeight: FontWeight.w500,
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
                if (demo != null) ...[
                  const SizedBox(height: 12),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: colors.fill,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    onPressed: () => controller.performDemoAction(demo.id),
                    child: Text(
                      demo.label,
                      style: AppText.subhead.copyWith(
                        color: colors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (controller.stepIndex > 0)
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        color: colors.fill,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                        onPressed: controller.previousStep,
                        child: Text(
                          'Back',
                          style: AppText.subhead.copyWith(
                            color: colors.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      color: colors.tint,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      onPressed: controller.nextStep,
                      child: Text(
                        current == total ? 'Finish' : 'Next',
                        style: AppText.subhead.copyWith(
                          color: colors.onTint,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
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
