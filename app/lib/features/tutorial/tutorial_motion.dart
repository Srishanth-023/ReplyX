import 'package:flutter/cupertino.dart';

/// Centralized animation timings and motion curves for ReplyX's guided tutorial.
///
/// Matches the synchronized TrackX motion contract while respecting
/// [MediaQuery.disableAnimationsOf] via [resolveDuration].
class TutorialMotion {
  const TutorialMotion._();

  static const Duration spotlightMorph = Duration(milliseconds: 720);
  static const Curve spotlightMorphCurve = Curves.easeInOutCubic;

  static const Duration cardReposition = Duration(milliseconds: 720);
  static const Curve cardRepositionCurve = Curves.easeInOutCubic;

  static const Duration modalEntrance = Duration(milliseconds: 280);
  static const Curve modalEntranceCurve = Curves.easeOutCubic;

  static const Duration modalToSpotlight = Duration(milliseconds: 260);
  static const Curve modalToSpotlightInCurve = Curves.easeOutCubic;
  static const Curve modalToSpotlightOutCurve = Curves.easeInCubic;

  static const Duration instructionCrossfade = Duration(milliseconds: 480);
  static const Curve instructionInCurve = Curves.easeOutCubic;
  static const Curve instructionOutCurve = Curves.easeInCubic;

  static const Duration stepCounter = Duration(milliseconds: 220);

  static const Duration progressIndicator = Duration(milliseconds: 320);
  static const Curve progressIndicatorCurve = Curves.easeOutCubic;

  static const Duration autoScroll = Duration(milliseconds: 450);
  static const Curve autoScrollCurve = Curves.easeInOutCubic;

  static const Duration emphasisUp = Duration(milliseconds: 520);
  static const Duration emphasisDown = Duration(milliseconds: 520);
  static const Curve emphasisCurve = Curves.easeInOut;
  static const int maxEmphasisCycles = 2;

  static const Duration stepDebounce = Duration(milliseconds: 140);
  static const Duration targetRetryDelay = Duration(milliseconds: 30);
  static const int maxTargetRetries = 8;

  static const Duration tabSwitchSettling = Duration(milliseconds: 175);

  static Duration resolve(Duration duration, {required bool reduceMotion}) =>
      reduceMotion ? Duration.zero : duration;
}
