# ReplyX Interactive Onboarding & Tutorial Architecture

ReplyX includes a self-contained, capability-aware interactive tutorial and practice sandbox built with pure Flutter overlays (`lib/features/tutorial/`), native Android SharedPreferences persistence (`TutorialChannel.kt`), and zero third-party showcase dependencies.

## Subsystem Structure

- `app/lib/features/tutorial/tutorial_models.dart`: Immutable models (`TutorialProgress`, `TutorialStep`, `TutorialModule`), enums (`TutorialLifecycleState`, `TutorialDirection`, `TutorialCutoutShape`, `TutorialRouteTarget`, `TutorialActionKind`, `TutorialCategory`), and stable target IDs (`TutorialTargetId`).
- `app/lib/features/tutorial/tutorial_motion.dart`: Synchronized animation durations and curves (`720ms` `easeInOutCubic` spotlight morph and destination-calculated card reposition, `480ms` instruction crossfade, `220ms` step counter, `320ms` progress bar, `450ms` auto-scroll, finite `maxEmphasisCycles = 2` border emphasis, `140ms` step debounce, `8 x 30ms` target retries, `175ms` tab settle) honoring `MediaQuery.disableAnimationsOf` via `TutorialMotion.resolve`.
- `app/lib/features/tutorial/tutorial_storage.dart`: `TutorialStorage` interface, `MethodChannelTutorialStorage` (`replyx/tutorial` channel; falls back safely on `MissingPluginException`), and `InMemoryTutorialStorage` for isolated widget tests.
- `app/lib/features/tutorial/tutorial_sandbox.dart`: In-memory `TutorialSandbox implements ReplyXBackend` seeded with synthetic callers (`Alex (Demo)`, `Jamie (Demo)`, `Family Contact (Demo)`, `Work Contact (Demo)` using `+15550199001`–`+15550199004`). Blocks real SMS, telephony, WhatsApp bridge, Accessibility, AlarmManager, and backup export side effects while logging `prohibitedOpAudit`.
- `app/lib/features/tutorial/tutorial_catalog.dart`: Capability-aware `essentialWalkthrough` (13 steps across home overview, master switch, default reply, timing, channels, simulated missed call, callback cancellation, log review, details, automation rules, temporary pause, and reliability) plus 11 modular guides (`module_rules` through `module_quick_controls`).
- `app/lib/features/tutorial/tutorial_target_registry.dart`: `TutorialTargetRegistry` and `TutorialTarget` (`KeyedSubtree`) resolving attached, finite `RenderBox` bounds in overlay coordinates and scrolling targets cleanly into view.
- `app/lib/features/tutorial/tutorial_spotlight_painter.dart`: Single-pass `PathFillType.evenOdd` `CustomPainter` with strict `shouldRepaint` (no `saveLayer` or offscreen blur passes).
- `app/lib/features/tutorial/tutorial_controller.dart`: Lifecycle state machine, generation-guarded target resolution, interrupted-session recovery, `NavigatorObserver` modal/route coordination (`createNavigatorObserver()` per Navigator), and Android back navigation handling.
- `app/lib/features/tutorial/tutorial_overlay.dart`: `TutorialScope`, `TutorialOverlayHost`, `_TutorialCardStage` (single-pass synchronous layout + synchronized `720ms` paint-offset transitions), `_TutorialPointerGate` (`RenderProxyBox` selective cutout passthrough), pinned-header/footer scrollable `_InstructionCard`, monochrome Welcome/Completion modals, and `_PracticeModePill`.
- `app/lib/features/tutorial/tutorial_feature_sheet.dart`: `maybeShowContextualFeatureTip` for one-time contextual sheets on secondary feature entry, automatically suppressed during active walkthroughs or if opted out.
- `app/lib/features/tutorial/help_tutorials_page.dart`: `HelpTutorialsPage` directory under **Settings > Appearance & System > Help & tutorials** for replaying the essential walkthrough, launching any module, toggling contextual tips, or resetting tutorial progress.
- `app/android/app/src/main/kotlin/arm/sri/cbe/TutorialChannel.kt`: Native handler for `replyx/tutorial` (`loadProgress`, `saveProgress`, `resetProgress`) storing JSON in isolated `replyx_tutorial_prefs` `SharedPreferences` via `AppExecutors.ui`.

## Safety & Isolation Contract

1. Entering practice mode swaps the active `ReplyXBackend` via `Native.setTutorialBackend(_sandbox)` and mounts a dedicated sandbox `AppController` in `AppScope`.
2. Production `arm.sri.cbe/native` and live `AppController` state receive zero mutating or sending calls during tutorial steps; sandbox teardown runs only when exiting or cancelling the tutorial, refreshing live status once control returns to ReplyX.
3. No real SMS (`SmsManager`), WhatsApp bridge (`BridgeClient.kt`), on-device Accessibility actions (`WhatsAppAutomationService.kt`), or Android runtime permission dialogs are invoked by any tutorial step or demo action.
4. Excluded WhatsApp integration (`BridgeClient.kt` and `server/`) remains unmodified.

## Verification

- Flutter: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze` (0 issues), and `flutter test --coverage` (`29` tests passed across `favorites_and_modes_test.dart`, `mobile_layout_test.dart`, `performance_benchmark_test.dart`, `replyx_features_test.dart`, and `tutorial_system_test.dart`, including `goldens/tutorial_welcome_dark.png`; `64.84%` LCOV coverage, `4483/6914` lines).
- Kotlin JVM unit tests: `./gradlew :app:testDebugUnitTest --no-daemon` (`37` tests passed, `0` failures, `0` errors, `0` skipped, including `TutorialChannelTest`).
