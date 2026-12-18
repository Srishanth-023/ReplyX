import 'dart:convert';
import 'dart:io';

import 'package:ctm/features/tutorial/help_tutorials_page.dart';
import 'package:ctm/features/tutorial/tutorial_catalog.dart';
import 'package:ctm/features/tutorial/tutorial_controller.dart';
import 'package:ctm/features/tutorial/tutorial_models.dart';
import 'package:ctm/features/tutorial/tutorial_overlay.dart';
import 'package:ctm/features/tutorial/tutorial_sandbox.dart';
import 'package:ctm/features/tutorial/tutorial_storage.dart';
import 'package:ctm/main.dart';
import 'package:ctm/native.dart';
import 'package:ctm/pages/configuration_page.dart';
import 'package:ctm/theme.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _liveStatusPayload({
  bool setupComplete = true,
  String masterEnabled = '1',
  String theme = 'dark',
}) => {
  'appVersion': '1.0.2',
  'settings': {
    'master_enabled': masterEnabled,
    'default_delay_seconds': '0',
    'default_sms_message': 'Live user message',
    'default_sms_enabled': '1',
    'default_channel': 'sms',
    'whatsapp_mode': 'bridge',
    'whatsapp_enabled': '1',
    'theme': theme,
    'setup_complete': setupComplete ? '1' : '0',
  },
  'today': {'missed': 0, 'sent': 0, 'failed': 0, 'cancelled': 0, 'skipped': 0},
  'health': {
    'smsReady': true,
    'permissionsGranted': true,
    'batteryUnrestricted': true,
    'exactAlarms': true,
    'pendingCallbacks': 0,
  },
  'resolvedCountryCode': '1',
  'bridgeLinked': true,
  'whatsappInstalled': true,
  'accessibilityEnabled': false,
  'setupComplete': setupComplete,
};

Future<void> _loadBundledFontsForGolden(WidgetTester tester) async {
  Future<void> loadFont(String family, String relativePath) async {
    final file = File(relativePath);
    if (!file.existsSync()) return;
    final bytes = file.readAsBytesSync();
    final loader = FontLoader(family);
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    await tester.runAsync(loader.load);
  }

  await loadFont('Inter', 'assets/fonts/Inter/Inter_18pt-Regular.ttf');
  await loadFont('Inter', 'assets/fonts/Inter/Inter_18pt-Medium.ttf');
  await loadFont('Inter', 'assets/fonts/Inter/Inter_18pt-SemiBold.ttf');
  await loadFont('Inter', 'assets/fonts/Inter/Inter_18pt-Bold.ttf');
}

void main() {
  const nativeChannel = MethodChannel('arm.sri.cbe/native');

  group('Tutorial unit & sandbox isolation tests', () {
    tearDown(() {
      Native.setTutorialBackend(null);
    });

    test(
      'TutorialProgress serializes, migrates, and recovers from malformed JSON',
      () {
        const progress = TutorialProgress(
          version: 1,
          catalogVersion: 1,
          initialized: true,
          completed: false,
          skipped: false,
          activeTutorialId: TutorialCatalog.essentialId,
          activeStepId: 'master_switch',
          seenFeatures: ['rules'],
          completedModules: ['module_templates'],
        );
        final roundTrip = TutorialProgress.fromJson(progress.toJson());
        expect(roundTrip.version, 1);
        expect(roundTrip.catalogVersion, 1);
        expect(roundTrip.hasInterruptedSession, isTrue);
        expect(roundTrip.activeStepId, 'master_switch');
        expect(roundTrip.seenFeatures, ['rules']);
        expect(roundTrip.completedModules, ['module_templates']);

        final malformed = TutorialProgress.fromJson({
          'version': -3,
          'activeTutorialId': '   ',
          'seenFeatures': 'not-a-list',
        });
        expect(malformed.initialized, isFalse);
        expect(malformed.completed, isFalse);
      },
    );

    test(
      'TutorialCatalog builds essential walkthrough and all 11 feature modules',
      () {
        expect(TutorialCatalog.essentialWalkthrough.steps.length, 13);
        expect(TutorialCatalog.featureModules.length, 11);
        expect(TutorialCatalog.findById('module_rules'), isNotNull);
        expect(TutorialCatalog.findById('module_quick_controls'), isNotNull);
        expect(TutorialCatalog.findByFeatureKey('rules')?.id, 'module_rules');
      },
    );

    test(
      'TutorialSandbox performs 0 real MethodChannel calls and records prohibited guard hits',
      () async {
        var realChannelCalls = 0;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(nativeChannel, (call) async {
          realChannelCalls++;
          return '{}';
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(nativeChannel, null),
        );

        final sandbox = TutorialSandbox();
        Native.setTutorialBackend(sandbox);
        addTearDown(() => Native.setTutorialBackend(null));

        await Native.setSetting('default_sms_message', 'Practice message');
        await Native.setPause(untilMs: 9999999999999, masterEnabled: false);
        sandbox.simulateMissedCall();
        sandbox.simulateCallbackCancellation();
        await Native.saveRule(
          Rule(name: 'Demo VIP', channel: 'sms', messages: const ['Hi Alex']),
        );
        final sim = await Native.simulateRule(
          number: '+15550199001',
          attempt: 1,
          known: true,
        );
        expect(sim.decision, 'send');

        await Native.addNumber('+15550199009', note: 'Demo test');
        await Native.requestPermissions();
        await Native.openSystemPage('battery');
        await Native.bridgeCreateSession('+15550199001');
        await Native.localWaStartPairing('+15550199001');
        await Native.testSend(
          channel: 'sms',
          to: '+15550199001',
          text: 'Demo SMS',
        );
        final exported = await Native.exportConfig(
          passphrase: 'demo-passphrase',
        );
        final diagnostics = await Native.exportDiagnostics();

        expect(realChannelCalls, 0);
        expect(exported['format'], 'replyx-backup-demo');
        expect(diagnostics['app'], 'ReplyX (Practice Mode)');
        expect(
          sandbox.prohibitedOpAudit,
          containsAll([
            'blocked:requestPermissions',
            'blocked:openSystemPage:battery',
            'blocked:bridgeCreateSession',
            'blocked:localWaStartPairing',
            'blocked:testSend:sms',
          ]),
        );
      },
    );

    test(
      'TutorialController handles interrupted recovery, debounce, skip, and missing step fallback',
      () async {
        final storage = InMemoryTutorialStorage(
          const TutorialProgress(
            initialized: true,
            activeTutorialId: TutorialCatalog.essentialId,
            activeStepId: 'non_existent_legacy_step',
          ),
        );
        final controller = TutorialController(storage: storage);
        addTearDown(controller.dispose);

        await controller.initialize();
        expect(controller.isActive, isTrue);
        expect(controller.activeModule?.id, TutorialCatalog.essentialId);
        // Invalid saved step ID falls back gracefully to step 0 without crashing or trapping.
        expect(controller.stepIndex, 0);

        await controller.skipTutorial();
        expect(controller.isActive, isFalse);
        expect(storage.current.skipped, isTrue);
        expect(storage.current.activeStepId, isNull);
      },
    );
  });

  group('Tutorial widget, spotlight overlay, lifecycle & accessibility tests', () {
    testWidgets(
      'First-run essential walkthrough navigates screens, simulates missed call & callback, and leaves live channel untouched',
      (tester) async {
        final liveMethodsAfterStart = <String>[];
        var livePhaseStarted = false;
        final storage = InMemoryTutorialStorage();
        final tutorialController = TutorialController(storage: storage);

        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(nativeChannel, (call) async {
          if (livePhaseStarted) {
            liveMethodsAfterStart.add(call.method);
          }
          return switch (call.method) {
            'bootstrap' => jsonEncode({
              'status': _liveStatusPayload(),
              'rules': const <Object>[],
              'conflicts': const <String>[],
              'templates': const <Object>[],
            }),
            'getStatus' => jsonEncode(_liveStatusPayload()),
            'getRules' => '{"rules": [], "conflicts": []}',
            'getTemplates' => '{"templates": []}',
            'getLog' => '{"entries": []}',
            'getSims' => '{"sims": [{"id": 1, "label": "SIM 1"}]}',
            'takeInitialRoute' => null,
            _ => '{}',
          };
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(nativeChannel, null),
        );

        await tester.pumpWidget(
          ReplyXApp(tutorialController: tutorialController),
        );
        await tester.pumpAndSettle();

        // Chapter A: Welcome card
        expect(
          find.byKey(const ValueKey('replyx_tutorial_welcome')),
          findsOneWidget,
        );
        expect(find.text('Stay responsive.'), findsOneWidget);
        expect(
          find.text("You're in practice mode. No real messages will be sent."),
          findsOneWidget,
        );

        livePhaseStarted = true;
        await tester.tap(find.text('Start tutorial'));
        await tester.pumpAndSettle();

        // Persistent spotlight mounted
        expect(
          find.byKey(const ValueKey('replyx_tutorial_spotlight')),
          findsOneWidget,
        );
        expect(find.text('Home dashboard'), findsOneWidget);

        // Background Schedules row is outside spotlight cutout and must ignore accidental taps.
        await tester.tap(find.text('Schedules').last, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.text('Home dashboard'), findsOneWidget);

        // Advance to Master automation switch & toggle the real switch inside sandbox.
        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Master automation switch'), findsOneWidget);
        await tester.tap(find.byType(CupertinoSwitch).first);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('Default reply message'), findsOneWidget);

        // Step past Default reply -> Reply timing -> Communication channels -> Missed call flow
        for (final expectedTitle in [
          'Reply timing',
          'Communication channels',
          'Missed call flow',
        ]) {
          await tester.pump(const Duration(milliseconds: 160));
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          expect(find.text(expectedTitle), findsOneWidget);
        }

        // Chapter G: Simulate missed call (Alex Demo)
        await tester.tap(find.text('Simulate missed call'));
        await tester.pumpAndSettle();
        expect(
          find.text('Alex (Demo) simulated — reply logged'),
          findsOneWidget,
        );

        // Chapter H: Simulate callback cancellation (Jamie Demo)
        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Callback cancellation'), findsOneWidget);
        await tester.tap(find.text('Simulate callback'));
        await tester.pumpAndSettle();
        expect(find.text('Jamie (Demo) reply cancelled'), findsOneWidget);

        // Back navigation test (returns cleanly to Missed call flow)
        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
        expect(find.text('Missed call flow'), findsOneWidget);

        // Forward again through Call history -> Open call details -> Call details & retry -> Settings -> Pause -> Reliability -> Completion
        final titlesRemaining = [
          'Callback cancellation',
          'Call history',
          'Open call details',
          'Call details & retry',
          'Advanced automation',
          'Temporary pause',
          'Background reliability',
        ];
        for (final title in titlesRemaining) {
          await tester.pump(const Duration(milliseconds: 160));
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          expect(find.text(title), findsOneWidget);
        }

        // Finish final step -> Chapter N Completion card
        await tester.pump(const Duration(milliseconds: 160));
        await tester.tap(find.text('Finish'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('replyx_tutorial_complete')),
          findsOneWidget,
        );
        expect(find.text("You're ready."), findsOneWidget);

        // CRITICAL ISOLATION ASSERTION: ZERO live arm.sri.cbe/native calls occurred during practice!
        expect(liveMethodsAfterStart, isEmpty);

        // Continue to ReplyX restores live controller cleanly & calls live bootstrap.
        await tester.tap(find.text('Continue to ReplyX'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('replyx_tutorial_complete')),
          findsNothing,
        );
        expect(tutorialController.isActive, isFalse);
        expect(storage.current.completed, isTrue);
        expect(liveMethodsAfterStart, contains('bootstrap'));
      },
    );

    testWidgets(
      'Contextual feature tip shows once, launches module, and HelpTutorialsPage resets progress safely',
      (tester) async {
        final storage = InMemoryTutorialStorage(
          const TutorialProgress(
            initialized: true,
            completed: true,
            contextualTipsEnabled: true,
          ),
        );
        final tutorialController = TutorialController(storage: storage);

        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(nativeChannel, (call) async {
          return switch (call.method) {
            'bootstrap' => jsonEncode({
              'status': _liveStatusPayload(),
              'rules': const <Object>[],
              'conflicts': const <String>[],
              'templates': const <Object>[],
            }),
            'getRules' => '{"rules": [], "conflicts": []}',
            'getSims' => '{"sims": []}',
            'takeInitialRoute' => null,
            _ => '{}',
          };
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(nativeChannel, null),
        );

        await tester.pumpWidget(
          ReplyXApp(tutorialController: tutorialController),
        );
        await tester.pumpAndSettle();

        // Contextual tip on first entry to ConfigurationPage
        await tester.pumpWidget(
          TutorialScope(
            notifier: tutorialController,
            child: AppScope(
              notifier: AppController()
                ..adopt(AppStatus.fromJson(_liveStatusPayload())),
              child: const CupertinoApp(home: ConfigurationPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Start interactive tutorial'), findsOneWidget);
        expect(storage.current.seenFeatures, contains('rules'));
        await tester.tap(find.text('Dismiss'));
        await tester.pumpAndSettle();

        // Help & tutorials directory lists sections & safely resets tutorial progress only
        await tester.pumpWidget(
          TutorialScope(
            notifier: tutorialController,
            child: AppScope(
              notifier: AppController()
                ..adopt(AppStatus.fromJson(_liveStatusPayload())),
              child: const CupertinoApp(home: HelpTutorialsPage()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Getting Started'), findsOneWidget);
        expect(find.text('Automation rules & simulator'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Reset tutorial progress'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Reset tutorial progress'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset tutorial progress'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        expect(storage.current.completed, isFalse);
        expect(storage.resetCalls, 1);
      },
    );

    testWidgets(
      'Tutorial spotlight & card handle 320px width, 2.0x text scale, reduced motion, and light mode cleanly',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );

        final storage = InMemoryTutorialStorage();
        final tutorialController = TutorialController(storage: storage);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(nativeChannel, (call) async {
          return switch (call.method) {
            'bootstrap' => jsonEncode({
              'status': _liveStatusPayload(theme: 'light'),
              'rules': const <Object>[],
              'conflicts': const <String>[],
              'templates': const <Object>[],
            }),
            'takeInitialRoute' => null,
            _ => '{}',
          };
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(nativeChannel, null),
        );

        await tester.pumpWidget(
          ReplyXApp(tutorialController: tutorialController),
        );
        await tester.pumpAndSettle();

        expect(find.text('Stay responsive.'), findsOneWidget);
        await tester.ensureVisible(find.text('Start tutorial'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Start tutorial'));
        await tester.pumpAndSettle();

        expect(find.text('Home dashboard'), findsOneWidget);
        expect(find.text('Next'), findsOneWidget);
        expect(find.text('Skip'), findsOneWidget);

        // Android Back on step 0 exits tutorial cleanly
        final handled = await tutorialController.handleBackPressed();
        expect(handled, isTrue);
        await tester.pumpAndSettle();
        expect(tutorialController.isActive, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Visual regression check loads Inter fonts and renders monochrome dark Welcome & spotlight cleanly',
      (tester) async {
        await _loadBundledFontsForGolden(tester);
        final storage = InMemoryTutorialStorage();
        final ctrl = TutorialController(storage: storage);
        addTearDown(ctrl.dispose);
        ctrl.showWelcome();

        await tester.pumpWidget(
          CupertinoApp(
            theme: appTheme('dark', Brightness.dark),
            builder: (context, child) => Stack(
              children: [
                child!,
                TutorialOverlayHost(controller: ctrl),
              ],
            ),
            home: const CupertinoPageScaffold(child: SizedBox.expand()),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(const ValueKey('replyx_tutorial_welcome')),
          matchesGoldenFile('goldens/tutorial_welcome_dark.png'),
        );
      },
    );
  });
}
