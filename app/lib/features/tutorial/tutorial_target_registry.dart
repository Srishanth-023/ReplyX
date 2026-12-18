import 'package:flutter/cupertino.dart';

import 'tutorial_motion.dart';

/// Resolved geometry of one highlighted tutorial target in overlay coordinates.
@immutable
class ResolvedTutorialTarget {
  const ResolvedTutorialTarget({
    required this.id,
    required this.rect,
    required this.context,
  });

  final String id;
  final Rect rect;
  final BuildContext context;
}

/// Centralized, lightweight registry for tutorial-tracked widgets.
///
/// Only specific UI landmarks attach a [TutorialTarget] wrapper, so scrolling
/// lists of hundreds of items do not allocate per-item [GlobalKey]s.
class TutorialTargetRegistry {
  TutorialTargetRegistry._();

  static final TutorialTargetRegistry instance = TutorialTargetRegistry._();

  final Map<String, GlobalKey> _keys = {};

  GlobalKey keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  void register(String id, GlobalKey key) {
    _keys[id] = key;
  }

  void unregister(String id, GlobalKey key) {
    if (_keys[id] == key) {
      _keys.remove(id);
    }
  }

  /// Resolves [targetId] geometry relative to [overlayContext], rejecting
  /// unmounted, zero-sized, offstage, or non-finite render boxes.
  ResolvedTutorialTarget? resolve(
    String targetId, {
    required BuildContext overlayContext,
    double padding = 6.0,
  }) {
    final key = _keys[targetId];
    final targetContext = key?.currentContext;
    if (key == null || targetContext == null || !targetContext.mounted) {
      return null;
    }
    final targetBox = targetContext.findRenderObject() as RenderBox?;
    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    if (targetBox == null ||
        overlayBox == null ||
        !targetBox.attached ||
        !overlayBox.attached ||
        !targetBox.hasSize ||
        !overlayBox.hasSize) {
      return null;
    }
    final size = targetBox.size;
    if (size.isEmpty || size.width <= 0 || size.height <= 0) {
      return null;
    }
    final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) {
      return null;
    }
    final inflated = Rect.fromLTWH(
      topLeft.dx - padding,
      topLeft.dy - padding,
      size.width + padding * 2,
      size.height + padding * 2,
    );
    final overlayBounds = Offset.zero & overlayBox.size;
    final clipped = inflated.intersect(overlayBounds);
    if (clipped.isEmpty) return null;
    return ResolvedTutorialTarget(
      id: targetId,
      rect: clipped,
      context: targetContext,
    );
  }

  /// Checks whether the target is comfortably visible inside the safe viewport
  /// and scrolls it into view via [Scrollable.ensureVisible] only when needed.
  Future<bool> ensureVisibleIfNeeded(
    String targetId, {
    required BuildContext overlayContext,
    required bool reduceMotion,
    double safeTopMargin = 104.0,
    double safeBottomMargin = 120.0,
  }) async {
    final key = _keys[targetId];
    final targetContext = key?.currentContext;
    if (targetContext == null || !targetContext.mounted) return false;
    final box = targetContext.findRenderObject() as RenderBox?;
    final overlayBox = overlayContext.findRenderObject() as RenderBox?;
    if (box == null ||
        overlayBox == null ||
        !box.attached ||
        !overlayBox.attached ||
        !box.hasSize) {
      return false;
    }
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final bottom = topLeft.dy + box.size.height;
    final overlayHeight = overlayBox.size.height;

    final comfortablyVisible =
        topLeft.dy >= safeTopMargin &&
        bottom <= overlayHeight - safeBottomMargin;
    if (comfortablyVisible) return false;

    await Scrollable.ensureVisible(
      targetContext,
      alignment: box.size.height <= overlayHeight * 0.45 ? 0.16 : 0.25,
      duration: TutorialMotion.resolve(
        TutorialMotion.autoScroll,
        reduceMotion: reduceMotion,
      ),
      curve: TutorialMotion.autoScrollCurve,
    );
    return true;
  }
}

/// Tags an existing widget as a named target for the guided tutorial without
/// affecting normal runtime layout or painting.
class TutorialTarget extends StatefulWidget {
  const TutorialTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<TutorialTarget> createState() => _TutorialTargetState();
}

class _TutorialTargetState extends State<TutorialTarget> {
  final GlobalKey _slotKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    TutorialTargetRegistry.instance.register(widget.id, _slotKey);
  }

  @override
  void didUpdateWidget(TutorialTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      TutorialTargetRegistry.instance.unregister(oldWidget.id, _slotKey);
      TutorialTargetRegistry.instance.register(widget.id, _slotKey);
    }
  }

  @override
  void dispose() {
    TutorialTargetRegistry.instance.unregister(widget.id, _slotKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _slotKey, child: widget.child);
}
