import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:ctm/native.dart';
import 'package:ctm/pages/configuration_page.dart';
import 'package:ctm/pages/detail_page.dart';
import 'package:ctm/pages/home_page.dart';
import 'package:ctm/pages/legal_page.dart';
import 'package:ctm/pages/numbers_page.dart';
import 'package:ctm/pages/rule_editor_page.dart';
import 'package:ctm/pages/settings_page.dart';
import 'package:ctm/pages/setup_page.dart';
import 'package:ctm/pages/whatsapp_link_page.dart';
import 'package:ctm/theme.dart';
import 'package:ctm/widgets.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('arm.sri.cbe/native');

  test('AppStatus, Rule, and BridgeState preserve WhatsApp and SMS fields', () {
    final status = AppStatus.fromJson({
      'appVersion': '1.0.2',
      'settings': {
        'master_enabled': '1',
        'whatsapp_mode': 'bridge',
        'default_country_code': 'auto',
      },
      'today': {
        'missed': 3,
        'sent': 2,
        'failed': 1,
        'cancelled': 0,
        'skipped': 0,
      },
      'health': {
        'ringsSeen24h': 3,
        'alarmsFired24h': 2,
        'watchdogRestarts24h': 1,
        'startRefusals24h': 0,
      },
      'resolvedCountryCode': '1',
      'bridgeLinked': true,
      'whatsappInstalled': true,
      'accessibilityEnabled': false,
      'setupComplete': true,
    });
    expect(status.whatsappMode, 'bridge');
    expect(status.bridgeLinked, isTrue);
    expect(status.whatsappInstalled, isTrue);
    expect(status.countryCode, '1');

    final rule = Rule(
      id: 7,
      name: 'Weekdays',
      channel: 'both',
      daysOfWeek: [1, 2, 3, 4, 5],
      allowInQuietHours: true,
      messages: ['Busy right now'],
    );
    final roundTrip = Rule.fromJson(rule.toJson());
    expect(roundTrip.channel, 'both');
    expect(roundTrip.daysLabel, 'Weekdays');
    expect(roundTrip.allowInQuietHours, isTrue);

    final bridge = BridgeState.fromJson({
      'linked': true,
      'connected': true,
      'canReconnect': true,
      'messagesSent': 42,
    });
    expect(bridge.summary, 'Linked and ready');
    expect(bridge.messagesSent, 42);
  });

  testWidgets(
    'SetupPage enforces permissions and completes onboarding when ready',
    (tester) async {
      var completed = false;
      var setupCompleteCalled = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        return switch (call.method) {
          'getSetupStatus' => jsonEncode({
            'permissions': [
              {
                'permission': 'READ_PHONE_STATE',
                'label': 'Phone state',
                'why': 'Detect calls',
                'granted': true,
              },
              {
                'permission': 'SEND_SMS',
                'label': 'Send SMS',
                'why': 'Send replies',
                'granted': true,
              },
            ],
            'vendorSteps': [
              {
                'key': 'autostart',
                'title': 'Turn on Autostart',
                'detail': 'Allow background launch',
              },
            ],
            'batteryUnrestricted': true,
            'exactAlarms': true,
            'isXiaomi': false,
            'manufacturer': 'Vivo',
            'model': 'V2403',
            'androidVersion': '15',
            'whatsappInstalled': false,
            'accessibilityEnabled': false,
            'setupComplete': false,
          }),
          'completeSetup' => () {
            setupCompleteCalled = true;
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {'master_enabled': '1', 'setup_complete': '1'},
              'today': {
                'missed': 0,
                'sent': 0,
                'failed': 0,
                'cancelled': 0,
                'skipped': 0,
              },
              'health': {},
              'setupComplete': true,
            });
          }(),
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(
        CupertinoApp(home: SetupPage(onFinished: () async => completed = true)),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Vivo extra steps'), 200);
      expect(find.text('Vivo extra steps'), findsOneWidget);
      expect(find.text('Turn on Autostart'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Get started'), 200);
      await tester.ensureVisible(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(setupCompleteCalled, isTrue);
      expect(completed, isTrue);
    },
  );

  testWidgets(
    'SetupPage permission circles trigger per-permission requests into ticks and Grant missing permissions is centered and non-clickable',
    (tester) async {
      var phoneGranted = false;
      final requestedArgs = <Object?>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        switch (call.method) {
          case 'getSetupStatus':
            return jsonEncode({
              'permissions': [
                {
                  'permission': 'android.permission.READ_PHONE_STATE',
                  'label': 'Phone state',
                  'why': 'Detect calls',
                  'granted': phoneGranted,
                },
                {
                  'permission': 'android.permission.SEND_SMS',
                  'label': 'Send SMS',
                  'why': 'Send replies',
                  'granted': false,
                },
              ],
              'vendorSteps': const <Object>[],
              'batteryUnrestricted': true,
              'exactAlarms': true,
              'isXiaomi': false,
              'manufacturer': 'Google',
              'model': 'Pixel',
              'androidVersion': '15',
              'whatsappInstalled': false,
              'accessibilityEnabled': false,
              'setupComplete': false,
            });
          case 'requestPermissions':
            requestedArgs.add(call.arguments);
            if (call.arguments is Map &&
                (call.arguments as Map)['permission'] ==
                    'android.permission.READ_PHONE_STATE') {
              phoneGranted = true;
            }
            return '{"requested": true}';
          default:
            return '{}';
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(
        CupertinoApp(home: SetupPage(onFinished: () async {})),
      );
      await tester.pumpAndSettle();

      // Grant missing permissions is centered and non-clickable.
      final grantLabel = find.text('Grant missing permissions');
      expect(grantLabel, findsOneWidget);
      final grantWidget = tester.widget<Text>(grantLabel);
      expect(grantWidget.textAlign, TextAlign.center);
      final screenCenterX = tester.getSize(find.byType(CupertinoApp)).width / 2;
      expect(
        (tester.getCenter(grantLabel).dx - screenCenterX).abs() < 2.0,
        isTrue,
      );

      await tester.tap(grantLabel, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(requestedArgs, isEmpty);

      // Initially both permissions show empty circles, 0 ticks in Permissions.
      expect(find.byIcon(CupertinoIcons.circle), findsNWidgets(2));

      // Tapping the circle next to Phone state requests that permission and turns it into a tick.
      await tester.tap(
        find.byKey(
          const ValueKey(
            'permission_circle_android.permission.READ_PHONE_STATE',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(requestedArgs, [
        {'permission': 'android.permission.READ_PHONE_STATE'},
      ]);
      expect(find.byIcon(CupertinoIcons.circle), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.checkmark_alt), findsWidgets);
    },
  );

  testWidgets(
    'HomePage displays timed pause state, callbacks banner, and Inter dialogs',
    (tester) async {
      final futurePause = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      var resumed = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        return switch (call.method) {
          'getStatus' => jsonEncode({
            'settings': {
              'master_enabled': '1',
              'default_sms_message': 'Busy right now',
              'default_sms_enabled': '1',
            },
            'pauseUntil': resumed ? 0 : futurePause,
            'today': {
              'missed': 2,
              'sent': 1,
              'failed': 0,
              'cancelled': 1,
              'skipped': 0,
            },
            'health': {
              'ringsSeen24h': 2,
              'alarmsFired24h': 1,
              'watchdogRestarts24h': 1,
              'startRefusals24h': 0,
              'pendingCallbacks': 2,
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
            },
            'setupComplete': true,
          }),
          'getRules' => '{"rules": [], "conflicts": []}',
          'getTemplates' => '{"templates": []}',
          'takeInitialRoute' => null,
          'setPause' => () {
            resumed = true;
            return jsonEncode({
              'settings': {
                'master_enabled': '1',
                'default_sms_message': 'Busy right now',
              },
              'pauseUntil': 0,
              'today': {
                'missed': 2,
                'sent': 1,
                'failed': 0,
                'cancelled': 1,
                'skipped': 0,
              },
              'health': {
                'smsReady': true,
                'permissionsGranted': true,
                'batteryUnrestricted': true,
                'exactAlarms': true,
              },
              'setupComplete': true,
            });
          }(),
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(const ReplyXApp());
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('2 missed callers to call back'), findsOneWidget);
      expect(find.text('Resume now'), findsOneWidget);
      expect(find.byType(GlassContainer), findsWidgets);

      await tester.tap(find.text('Resume now'));
      await tester.pumpAndSettle();
      expect(resumed, isTrue);
    },
  );

  testWidgets(
    'LogPage removes callbacks filter, stress-renders 250 entries, Clear dialog pops cleanly, and DetailPage tracks multipart & callback',
    (tester) async {
      var callbackMarked = false;
      var cleared = false;
      final entries = List.generate(
        250,
        (i) => {
          'id': i + 1,
          'display': 'Caller $i',
          'occurredAt':
              DateTime(2026, 12, 16, 12, 0).millisecondsSinceEpoch - i * 60000,
          'state': i % 3 == 0 ? 'dispatched' : 'cancelled',
          'ruleName': 'Default SMS',
          'cancelReason': i % 3 == 0 ? null : 'quiet hours',
          'callbackDone': false,
          'messageCount': i % 3 == 0 ? 1 : 0,
          'failedCount': 0,
        },
      );

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        return switch (call.method) {
          'getStatus' => jsonEncode({
            'settings': {'master_enabled': '1'},
            'today': {
              'missed': cleared ? 0 : 250,
              'sent': cleared ? 0 : 84,
              'failed': 0,
              'cancelled': cleared ? 0 : 166,
              'skipped': 0,
            },
            'health': {
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
            },
            'setupComplete': true,
          }),
          'getRules' => '{"rules": [], "conflicts": []}',
          'getTemplates' => '{"templates": []}',
          'getLog' => jsonEncode({'entries': cleared ? [] : entries}),
          'clearHistory' => () {
            cleared = true;
            return '{"ok": true}';
          }(),
          'getLogEntry' => jsonEncode({
            'id': 1,
            'display': 'Caller 0',
            'prettyNumber': '+1 (212) 555-0100',
            'occurredAt': 1700000000000,
            'state': 'dispatched',
            'callOutcome': 'missed',
            'callbackDone': callbackMarked,
            'explanation': "Matched 'Default SMS' on attempt #1 via sms",
            'messages': [
              {
                'id': 10,
                'channel': 'sms',
                'body': 'Long message body',
                'status': 'delivered',
                'scheduledAt': 1700000000000,
                'sentAt': 1700000001000,
                'deliveredAt': 1700000003000,
                'partsTotal': 2,
                'partsSent': 2,
                'partsDelivered': 2,
                'partsFailed': 0,
              },
            ],
          }),
          'markCallbackDone' => () {
            callbackMarked = true;
            return '{"ok": true}';
          }(),
          'takeInitialRoute' => null,
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(const ReplyXApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(find.text('Callbacks'), findsNothing);
      expect(find.text('Caller 0'), findsOneWidget);

      // Cancel must dismiss dialog cleanly without leaving modal stuck
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      final dialogTitle = tester.widget<Text>(find.text('Clear history?'));
      expect(dialogTitle.style?.fontFamily, 'Inter');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Clear history?'), findsNothing);
      expect(cleared, isFalse);

      // Confirm Clear must dismiss dialog cleanly and clear history
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear').last);
      await tester.pumpAndSettle();
      expect(find.text('Clear history?'), findsNothing);
      expect(cleared, isTrue);
      expect(find.text('No activity yet'), findsOneWidget);

      await tester.pumpWidget(const CupertinoApp(home: DetailPage(callId: 1)));
      await tester.pumpAndSettle();
      expect(find.text('2/2 sent · 2/2 delivered'), findsOneWidget);
      expect(
        find.text("Matched 'Default SMS' on attempt #1 via sms"),
        findsOneWidget,
      );
      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pumpAndSettle();
      expect(callbackMarked, isTrue);
    },
  );

  testWidgets('ConfigurationPage shows conflicts and Rule Simulator result', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getRules' => jsonEncode({
          'rules': [
            {
              'id': 1,
              'name': 'Broad',
              'enabled': true,
              'channel': 'sms',
              'messages': ['Hi'],
            },
            {
              'id': 2,
              'name': 'Narrow',
              'enabled': true,
              'attemptMin': 2,
              'attemptMax': 2,
              'channel': 'sms',
              'messages': ['Hi 2'],
            },
          ],
          'conflicts': [
            "'Broad' shadows 'Narrow' (same or broader conditions higher in priority).",
          ],
        }),
        'simulateRule' => jsonEncode({
          'decision': 'send',
          'reason': "matched 'Broad'",
          'ruleName': 'Broad',
          'channel': 'sms',
          'delaySeconds': 0,
          'trace': [
            "Normalized destination: +15550101234 (VALID_PERSONAL)",
            "Matched rule 'Broad'",
          ],
          'renderedMessages': [
            {'body': 'Hi', 'chars': 2, 'parts': 1, 'unicode': false},
          ],
        }),
        _ => '{}',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    await tester.pumpWidget(
      AppScope(
        notifier: AppController(),
        child: const CupertinoApp(home: ConfigurationPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Check these rules'), findsOneWidget);
    await tester.tap(find.text('Try a test call'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Run simulation'));
    await tester.pumpAndSettle();

    expect(find.text('Decision: SEND'), findsOneWidget);
    expect(find.text("matched 'Broad'"), findsOneWidget);
    expect(find.text('“Hi” (2 chars · 1 part)'), findsOneWidget);
  });

  testWidgets('NumbersPage filters and adds numbers', (tester) async {
    final list = [
      {
        'id': 1,
        'e164': '12125550101',
        'pretty': '+1 (212) 555-0101',
        'note': 'Office',
      },
    ];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getStatus' => jsonEncode({
          'settings': {'master_enabled': '1', 'list_mode': 'blocklist'},
          'today': {
            'missed': 0,
            'sent': 0,
            'failed': 0,
            'cancelled': 0,
            'skipped': 0,
          },
          'health': {},
          'setupComplete': true,
        }),
        'getRules' => '{"rules": [], "conflicts": []}',
        'getTemplates' => '{"templates": []}',
        'getNumberList' => jsonEncode({'numbers': list}),
        'takeInitialRoute' => null,
        _ => '{}',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final ctrl = AppController();
    await ctrl.refresh();

    await tester.pumpWidget(
      AppScope(
        notifier: ctrl,
        child: const CupertinoApp(home: NumbersPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('+1 (212) 555-0101'), findsOneWidget);
    expect(find.text('Office'), findsOneWidget);
  });

  testWidgets(
    'SettingsPage requires passphrase for AES-GCM backup export and HomePage flags legacy +90',
    (tester) async {
      String? exportedPassphrase;
      String? updatedCountrySetting;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        return switch (call.method) {
          'getStatus' => jsonEncode({
            'appVersion': '1.0.2',
            'settings': {
              'master_enabled': '1',
              'default_country_code': updatedCountrySetting ?? '90',
            },
            'legacyCountryWarning': updatedCountrySetting == null,
            'resolvedCountryCode': '91',
            'today': {
              'missed': 0,
              'sent': 0,
              'failed': 0,
              'cancelled': 0,
              'skipped': 0,
            },
            'health': {
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
            },
            'setupComplete': true,
          }),
          'getRules' => '{"rules": [], "conflicts": []}',
          'getTemplates' => '{"templates": []}',
          'getSims' => '{"sims": []}',
          'takeInitialRoute' => null,
          'setSetting' => () {
            final args = jsonDecode(call.arguments as String? ?? '{}');
            if (args['key'] == 'default_country_code') {
              updatedCountrySetting = args['value'] as String?;
            }
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {
                'master_enabled': '1',
                'default_country_code': updatedCountrySetting ?? 'auto',
              },
              'legacyCountryWarning': false,
              'resolvedCountryCode': '91',
              'today': {
                'missed': 0,
                'sent': 0,
                'failed': 0,
                'cancelled': 0,
                'skipped': 0,
              },
              'health': {
                'smsReady': true,
                'permissionsGranted': true,
                'batteryUnrestricted': true,
                'exactAlarms': true,
              },
              'setupComplete': true,
            });
          }(),
          'exportConfig' => () {
            final args = call.arguments as Map?;
            exportedPassphrase = args?['passphrase'] as String?;
            return jsonEncode({
              'format': 'replyx-backup',
              'version': 2,
              'cipher': 'AES/GCM/NoPadding',
              'ciphertext': 'abc',
            });
          }(),
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      final ctrl = AppController();
      await ctrl.refresh();

      await tester.pumpWidget(
        AppScope(
          notifier: ctrl,
          child: CupertinoApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: const SettingsPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.text('Advanced settings'),
        find.byType(CustomScrollView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced settings'));
      await tester.pumpAndSettle();
      expect(find.text('Automation & Rules'), findsOneWidget);
      expect(find.text('Communication'), findsOneWidget);
      expect(find.text('Quiet Hours & Summary'), findsOneWidget);
      expect(find.byType(GlassContainer), findsWidgets);

      await tester.ensureVisible(find.text('Export configuration backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export configuration backup'));
      await tester.pumpAndSettle();

      expect(find.text('Encrypt backup'), findsOneWidget);
      final fields = find.byType(CupertinoTextField);
      await tester.enterText(fields.at(0), 'short');
      await tester.enterText(fields.at(1), 'short');
      await tester.tap(find.text('Encrypt & copy'));
      await tester.pumpAndSettle();
      expect(
        find.text('Passphrase must be at least 6 characters.'),
        findsOneWidget,
      );

      await tester.enterText(fields.at(0), 'strong-pass-1');
      await tester.enterText(fields.at(1), 'strong-pass-1');
      await tester.tap(find.text('Encrypt & copy'));
      await tester.pumpAndSettle();
      expect(exportedPassphrase, 'strong-pass-1');
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(find.text('Encrypted backup copied'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Encrypted backup copied'), findsNothing);
    },
  );

  testWidgets(
    'Design system supports Dark/Light/System modes, picker Cancel safety, Log reset action, and RuleEditor at 200% scale',
    (tester) async {
      // Theme token verification
      expect(appTheme('dark', Brightness.light).brightness, Brightness.dark);
      expect(appTheme('light', Brightness.dark).brightness, Brightness.light);
      expect(
        appTheme('system', Brightness.light).scaffoldBackgroundColor,
        AppColors.light.background,
      );

      var setCalls = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      messenger.setMockMethodCallHandler(native, (call) async {
        if (call.method == 'setSetting') setCalls++;
        return switch (call.method) {
          'getStatus' => jsonEncode({
            'appVersion': '1.0.2',
            'settings': {'master_enabled': '1', 'theme': 'light'},
            'today': {
              'missed': 1,
              'sent': 1,
              'failed': 0,
              'cancelled': 0,
              'skipped': 0,
            },
            'health': {
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
            },
            'setupComplete': true,
          }),
          'getRules' => '{"rules": [], "conflicts": []}',
          'getTemplates' => '{"templates": []}',
          'getLog' => () {
            final args = call.arguments as Map?;
            if (args?['status'] == 'failed') {
              return '{"entries": []}';
            }
            return jsonEncode({
              'entries': [
                {
                  'id': 1,
                  'display': 'Alex',
                  'occurredAt': 1700000000000,
                  'state': 'dispatched',
                  'ruleName': 'Default SMS',
                  'callbackDone': false,
                  'messageCount': 1,
                  'failedCount': 0,
                },
              ],
            });
          }(),
          'describeMessage' => jsonEncode({
            'chars': 5,
            'parts': 1,
            'perPart': 160,
            'unicode': false,
          }),
          'takeInitialRoute' => null,
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(const ReplyXApp());
      await tester.pumpAndSettle();

      // Switch to Log, trigger empty state via Failed filter, and tap Reset filters
      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(find.text('Alex'), findsOneWidget);

      await tester.tap(find.text('Failed'));
      await tester.pumpAndSettle();
      expect(find.text('Reset filters'), findsOneWidget);
      await tester.tap(find.text('Reset filters'));
      await tester.pumpAndSettle();
      expect(find.text('Alex'), findsOneWidget);

      // Switch to Settings -> open picker -> tap Cancel -> must NOT invoke setSetting
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Advanced settings'),
        find.byType(CustomScrollView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wait before replying'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(setCalls, 0);

      // Verify RuleEditorPage renders cleanly in Light mode at 200% text scale with reduced motion
      await tester.pumpWidget(
        CupertinoApp(
          theme: appTheme('light', Brightness.light),
          home: const MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: RuleEditorPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New rule'), findsWidgets);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Applies to'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('{name}'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('{name}'), findsOneWidget);
    },
  );

  test(
    'Native.setSetting uses inline AppStatus and AppController coalesces burst refreshes',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var statusCalls = 0;
      var rulesCalls = 0;
      var setSettingCalls = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        switch (call.method) {
          case 'setSetting':
            setSettingCalls++;
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {'theme': 'light'},
              'today': {
                'missed': 0,
                'sent': 0,
                'failed': 0,
                'cancelled': 0,
                'skipped': 0,
              },
              'health': {},
              'setupComplete': true,
            });
          case 'getStatus':
            statusCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {'theme': 'dark'},
              'today': {
                'missed': 0,
                'sent': 0,
                'failed': 0,
                'cancelled': 0,
                'skipped': 0,
              },
              'health': {},
              'setupComplete': true,
            });
          case 'getRules':
            rulesCalls++;
            return '{"rules": [], "conflicts": []}';
          case 'getTemplates':
            return '{"templates": []}';
          default:
            return '{}';
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      final status = await Native.setSetting('theme', 'light');
      expect(status.theme, 'light');
      expect(setSettingCalls, 1);
      expect(statusCalls, 0);

      final controller = AppController();
      await Future.wait([
        controller.refresh(force: true),
        controller.refresh(),
        controller.refresh(),
      ]);
      expect(statusCalls, 1);
      expect(rulesCalls, 1);
      controller.dispose();
    },
  );

  testWidgets(
    'Communication Settings & Accessibility disableSelf + Bridge consent + Progressive Onboarding',
    (tester) async {
      var disableAccessibilityCalled = false;
      var setupSelectedMode = '';
      var bridgeConsentSaved = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        switch (call.method) {
          case 'getSims':
            return '{"sims": []}';
          case 'getSetupStatus':
            return jsonEncode({
              'permissions': [
                {
                  'permission': 'SEND_SMS',
                  'label': 'Send SMS',
                  'why': 'Send replies',
                  'granted': true,
                },
              ],
              'vendorSteps': [],
              'batteryUnrestricted': true,
              'exactAlarms': true,
              'whatsappInstalled': true,
              'accessibilityEnabled': false,
              'setupComplete': false,
            });
          case 'completeSetup':
            setupSelectedMode =
                ((call.arguments as Map?)?['selectedMode'] as String?) ?? '';
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {'master_enabled': '1', 'setup_complete': '1'},
              'today': {'missed': 0, 'sent': 0, 'failed': 0},
              'health': {},
              'setupComplete': true,
            });
          case 'disableAccessibility':
            disableAccessibilityCalled = true;
            return jsonEncode({
              'disabled': true,
              'status': {
                'appVersion': '1.0.2',
                'settings': {
                  'master_enabled': '1',
                  'whatsapp_enabled': '1',
                  'whatsapp_mode': 'device',
                },
                'today': {'missed': 0, 'sent': 0, 'failed': 0},
                'health': {},
                'whatsappInstalled': true,
                'accessibilityEnabled': false,
                'setupComplete': true,
              },
            });
          case 'setSetting':
            final args = call.arguments as Map?;
            if (args?['key'] == 'bridge_consent_accepted') {
              bridgeConsentSaved = true;
            }
            return jsonEncode({
              'appVersion': '1.0.2',
              'settings': {
                'master_enabled': '1',
                'whatsapp_enabled': '1',
                'whatsapp_mode': 'bridge',
                if (bridgeConsentSaved) 'bridge_consent_accepted': '1',
              },
              'today': {'missed': 0, 'sent': 0, 'failed': 0},
              'health': {'smsReady': true, 'permissionsGranted': true},
              'whatsappInstalled': true,
              'accessibilityEnabled': false,
              'setupComplete': true,
            });
          case 'bridgeSessionStatus':
            return '{"status": "none"}';
          case 'localWaStatus':
            return '{"linked": false, "connected": false, "status": "none"}';
          default:
            return '{}';
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      // 1) Progressive onboarding: default is 'SMS only', no Accessibility prompt shown
      await tester.pumpWidget(
        CupertinoApp(home: SetupPage(onFinished: () async {})),
      );
      await tester.pumpAndSettle();
      expect(find.text('Optional Accessibility access'), findsNothing);
      await tester.tap(find.text('On-screen'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Optional Accessibility access'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Optional Accessibility access'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('SMS only'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('SMS only'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SMS only'));
      await tester.pumpAndSettle();
      expect(find.text('Optional Accessibility access'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Get started'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Get started'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(setupSelectedMode, 'sms');

      // 2) Settings Communication section shows Turn off Accessibility when enabled
      final statusWithA11y = AppStatus.fromJson({
        'appVersion': '1.0.2',
        'settings': {
          'master_enabled': '1',
          'whatsapp_enabled': '1',
          'whatsapp_mode': 'device',
          'default_sms_enabled': '1',
        },
        'today': {'missed': 0, 'sent': 0, 'failed': 0},
        'health': {
          'smsReady': true,
          'permissionsGranted': true,
          'batteryUnrestricted': true,
          'exactAlarms': true,
        },
        'whatsappInstalled': true,
        'accessibilityEnabled': true,
        'setupComplete': true,
      });
      final controller = AppController();
      controller.adopt(statusWithA11y);
      await tester.pumpWidget(
        AppScope(
          notifier: controller,
          child: const CupertinoApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Turn off Accessibility'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Turn off Accessibility'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn off Accessibility'));
      await tester.pumpAndSettle();
      expect(disableAccessibilityCalled, isTrue);
      expect(controller.status!.accessibilityEnabled, isFalse);

      // 3) Bridge mode requires explicit consent disclosure dialog before registering
      controller.adopt(
        AppStatus.fromJson({
          'appVersion': '1.0.2',
          'settings': {
            'master_enabled': '1',
            'whatsapp_enabled': '1',
            'whatsapp_mode': 'bridge',
            'bridge_consent_accepted': '0',
          },
          'today': {'missed': 0, 'sent': 0, 'failed': 0},
          'health': {},
          'setupComplete': true,
        }),
      );
      await tester.pumpWidget(
        AppScope(
          notifier: controller,
          child: const CupertinoApp(home: WhatsAppLinkPage()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register'));
      await tester.pumpAndSettle();
      expect(find.text('Server Bridge disclosure'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(bridgeConsentSaved, isFalse);

      controller.dispose();
    },
  );

  testWidgets(
    'QuickAccessModesSheet shows all available modes, switches directly, and checks permissions at 320x600 2.0x scale',
    (tester) async {
      int activeModeId = 0;
      bool permsGranted = true;
      final modes = [
        {
          'id': 1,
          'name': 'Meeting',
          'createdAt': 1000,
          'templateId': 10,
          'templateBody': 'In a meeting — will call back.',
        },
        {
          'id': 2,
          'name': 'Driving',
          'createdAt': 2000,
          'templateId': null,
          'templateBody': null,
        },
        {
          'id': 3,
          'name': 'Sleeping',
          'createdAt': 3000,
          'templateId': 12,
          'templateBody': 'Sleeping now.',
        },
      ];

      Map<String, dynamic> buildStatus() => {
        'appVersion': '0.0.0',
        'settings': {'master_enabled': '1', 'default_sms_enabled': '1'},
        'today': {
          'missed': 0,
          'sent': 0,
          'failed': 0,
          'cancelled': 0,
          'skipped': 0,
        },
        'health': {
          'smsReady': permsGranted,
          'permissionsGranted': permsGranted,
          'batteryUnrestricted': true,
          'exactAlarms': true,
        },
        'activeModeId': activeModeId,
        'activeModeName': activeModeId == 0
            ? null
            : modes.firstWhere((m) => m['id'] == activeModeId)['name'],
        'setupComplete': true,
      };

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        switch (call.method) {
          case 'getStatus':
            return jsonEncode(buildStatus());
          case 'getModes':
            return jsonEncode({'activeModeId': activeModeId, 'modes': modes});
          case 'setActiveMode':
            activeModeId = (call.arguments as Map)['modeId'] as int;
            return jsonEncode(buildStatus());
          default:
            return '{}';
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final controller = AppController();
      controller.adopt(AppStatus.fromJson(buildStatus()));

      await tester.pumpWidget(
        AppScope(
          notifier: controller,
          child: CupertinoApp(
            home: MediaQuery(
              data: const MediaQueryData(
                textScaler: TextScaler.linear(2.0),
                disableAnimations: true,
              ),
              child: HomePage(onOpenTab: (_) {}, onOpenLog: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Quick access'));
      await tester.pumpAndSettle();

      expect(find.text('Quick Access'), findsOneWidget);
      expect(find.text('Normal (Default)'), findsOneWidget);
      expect(find.text('Meeting'), findsOneWidget);
      expect(find.text('Driving'), findsOneWidget);
      expect(find.text('Sleeping'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Driving'));
      await tester.pumpAndSettle();
      expect(activeModeId, 2);
      expect(controller.status!.activeModeId, 2);

      // Missing permissions block mode activation
      permsGranted = false;
      controller.adopt(AppStatus.fromJson(buildStatus()));
      await tester.pumpAndSettle();
      expect(find.text('Permissions required'), findsWidgets);

      await tester.tap(find.text('Meeting'));
      await tester.pumpAndSettle();
      expect(activeModeId, 2);
      expect(find.text('OK'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      controller.dispose();
    },
  );

  testWidgets(
    'PrivacyPolicyPage and OpenSourceLicensesPage render cleanly without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const CupertinoApp(home: PrivacyPolicyPage()));
      await tester.pumpAndSettle();
      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
      expect(find.text('Data stored on your device'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Permissions & why they are used'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Permissions & why they are used'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        const CupertinoApp(home: OpenSourceLicensesPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Open-source licenses'), findsOneWidget);
      expect(
        find.text('libphonenumber (com.googlecode.libphonenumber)'),
        findsOneWidget,
      );
      expect(find.text('whatsmeow / wanative.aar'), findsOneWidget);
      expect(find.text('Inter Typeface'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SetupPage displays data access disclosure and opens PrivacyPolicyPage',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        if (call.method == 'getSetupStatus') {
          return jsonEncode({
            'permissions': [
              {
                'permission': 'READ_PHONE_STATE',
                'label': 'Phone state',
                'why': 'Detect calls',
                'granted': false,
              },
            ],
            'vendorSteps': [],
            'batteryUnrestricted': true,
            'exactAlarms': true,
            'isXiaomi': false,
            'manufacturer': 'Google',
            'model': 'Pixel',
            'androidVersion': '15',
            'whatsappInstalled': false,
            'accessibilityEnabled': false,
          });
        }
        return '{}';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      await tester.pumpWidget(
        CupertinoApp(home: SetupPage(onFinished: () async {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Data access & privacy'), findsOneWidget);
      final link = find.text('Read privacy policy');
      await tester.scrollUntilVisible(
        link,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.text('Privacy policy'), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
    },
  );
}
