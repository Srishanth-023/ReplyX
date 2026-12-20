import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:ctm/native.dart';
import 'package:ctm/pages/guide_page.dart';
import 'package:ctm/pages/home_page.dart';
import 'package:ctm/pages/modes_page.dart';
import 'package:ctm/pages/setup_page.dart';
import 'package:ctm/pages/voicemail_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('arm.sri.cbe/native');

  testWidgets('Home opens VoicemailPage showing saved voicemail and settings', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getVoicemails' => jsonEncode({
          'unreadCount': 1,
          'voicemails': [
            {
              'id': 7,
              'display': 'Mom',
              'prettyNumber': '+1 212-555-0155',
              'filePath': '/data/user/0/arm.sri.cbe/files/voicemails/vm_1.m4a',
              'durationMs': 12000,
              'greetingSource': 'recording',
              'greetingLabel': 'Favorite · Mom (Driving)',
              'createdAt': 1700000000000,
              'isRead': false,
            },
          ],
        }),
        'getVoicemailStorageStats' => jsonEncode({
          'voicemailsBytes': 12288,
          'greetingsBytes': 4096,
          'totalBytes': 16384,
          'voicemailCount': 1,
          'greetingCount': 1,
          'orphanCount': 0,
        }),
        'getSetupStatus' => jsonEncode({
          'permissions': [
            {
              'permission': 'android.permission.RECORD_AUDIO',
              'label': 'Microphone',
              'why': 'Records voicemail',
              'granted': true,
            },
            {
              'permission': 'android.permission.ANSWER_PHONE_CALLS',
              'label': 'Answer / end calls',
              'why': 'Answers call',
              'granted': true,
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
          'setupComplete': true,
        }),
        'getStatus' => jsonEncode({
          'appVersion': '1.0.2',
          'settings': {
            'master_enabled': '1',
            'voicemail_enabled': '1',
            'voicemail_answer_delay_seconds': '20',
            'voicemail_max_duration_seconds': '60',
            'voicemail_greeting_mode': 'tts',
            'voicemail_greeting_text':
                'Hi, please leave a message after the beep.',
          },
          'today': {'missed': 0, 'sent': 0, 'failed': 0},
          'health': {},
          'setupComplete': true,
          'voicemailEnabled': true,
          'unreadVoicemailsCount': 1,
        }),
        _ => jsonEncode({'ok': true}),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final controller = AppController();
    controller.adopt(
      AppStatus.fromJson({
        'appVersion': '1.0.2',
        'settings': {
          'master_enabled': '1',
          'voicemail_enabled': '1',
          'voicemail_answer_delay_seconds': '20',
          'voicemail_max_duration_seconds': '60',
          'voicemail_greeting_mode': 'tts',
          'voicemail_greeting_text':
              'Hi, please leave a message after the beep.',
        },
        'today': {'missed': 0, 'sent': 0, 'failed': 0},
        'health': {},
        'setupComplete': true,
        'voicemailEnabled': true,
        'unreadVoicemailsCount': 1,
      }),
    );

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: CupertinoApp(
          home: HomePage(onOpenTab: (_) {}, onOpenLog: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final vmTile = find.text('Voicemail');
    await tester.scrollUntilVisible(vmTile, 200);
    await tester.pumpAndSettle();
    expect(find.text('1 new'), findsOneWidget);

    await tester.tap(vmTile);
    await tester.pumpAndSettle();

    expect(find.byType(VoicemailPage), findsOneWidget);
    expect(find.text('Auto-answer voicemail'), findsOneWidget);
    await tester.dragUntilVisible(find.text('More options'), find.byType(ListView).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More options'));
    await tester.pumpAndSettle();
    expect(find.text('Custom, schedule & favorite voicemail'), findsOneWidget);
    expect(find.text("Favorite callers' voicemail"), findsOneWidget);
    expect(find.text('Voicemail schedules'), findsOneWidget);
    expect(find.text('Voicemail by Mode'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Default greeting voice'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Default greeting voice'), findsOneWidget);
    expect(find.text('Text to voice'), findsOneWidget);
    expect(find.text('My recording'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Mom'), 250);
    await tester.pumpAndSettle();
    expect(find.text('Mom'), findsOneWidget);
    expect(find.textContaining('Favorite · Mom (Driving)'), findsOneWidget);
  });

  testWidgets('ModesPage shows per-mode voicemail and GuidePage opens cleanly', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getModes' => jsonEncode({
          'activeModeId': 1,
          'modes': [
            {
              'id': 1,
              'name': 'Driving',
              'voicemailEnabled': true,
              'voicemailGreetingMode': 'tts',
              'voicemailText': 'Driving now, leave a message.',
            },
          ],
        }),
        'getSetupStatus' => jsonEncode({
          'permissions': [
            {
              'permission': 'android.permission.READ_PHONE_STATE',
              'label': 'Phone state',
              'why': 'Detects calls',
              'granted': true,
              'group': 'core',
              'optional': false,
            },
            {
              'permission': 'android.permission.RECORD_AUDIO',
              'label': 'Microphone',
              'why': 'Records voicemail',
              'granted': false,
              'group': 'voicemail',
              'optional': true,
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
          'setupComplete': true,
        }),
        _ => jsonEncode({'ok': true}),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final controller = AppController();
    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: const CupertinoApp(home: ModesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Driving'), findsOneWidget);
    expect(find.textContaining('Custom voicemail'), findsOneWidget);
    expect(find.text('Add Mode widget to home screen'), findsOneWidget);

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: const CupertinoApp(home: GuidePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Guide & Help'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: CupertinoApp(
          home: SetupPage(reviewMode: true, onFinished: () async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    expect(find.text('Only for voicemail'), findsOneWidget);
    expect(find.text('Grant'), findsOneWidget);
  });
}
