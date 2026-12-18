import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import 'tutorial_models.dart';

/// Renders the dimmed backdrop and clean monochrome cutout border(s) using a single
/// `PathFillType.evenOdd` pass (zero `saveLayer`, zero offscreen blur overhead).
class TutorialSpotlightPainter extends CustomPainter {
  const TutorialSpotlightPainter({
    required this.cutouts,
    required this.borderRadius,
    required this.shape,
    required this.scrimColor,
    required this.borderColor,
    required this.emphasis,
  });

  final List<Rect> cutouts;
  final double borderRadius;
  final TutorialCutoutShape shape;
  final Color scrimColor;
  final Color borderColor;
  final double emphasis;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(fullRect);

    for (final rect in cutouts) {
      if (rect.isEmpty) continue;
      if (shape == TutorialCutoutShape.circle) {
        final radius = math.max(rect.width, rect.height) * 0.5;
        path.addOval(Rect.fromCircle(center: rect.center, radius: radius));
      } else {
        path.addRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(borderRadius)),
        );
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = scrimColor
        ..style = PaintingStyle.fill,
    );

    if (cutouts.isEmpty) return;

    final borderPaint = Paint()
      ..color = borderColor.withValues(
        alpha: (0.72 + emphasis * 0.28).clamp(0.0, 1.0),
      )
      ..strokeWidth = 1.4 + emphasis * 1.1
      ..style = PaintingStyle.stroke;

    for (final rect in cutouts) {
      if (rect.isEmpty) continue;
      if (shape == TutorialCutoutShape.circle) {
        final radius = math.max(rect.width, rect.height) * 0.5;
        canvas.drawCircle(rect.center, radius, borderPaint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(borderRadius)),
          borderPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(TutorialSpotlightPainter oldDelegate) =>
      !listEquals(oldDelegate.cutouts, cutouts) ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.shape != shape ||
      oldDelegate.scrimColor != scrimColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.emphasis != emphasis;
}
