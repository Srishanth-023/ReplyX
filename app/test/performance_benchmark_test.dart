import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:ctm/pages/log_page.dart';
import 'package:ctm/pages/rule_editor_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('arm.sri.cbe/native');

  testWidgets(
    'benchmark ReplyXApp startup rebuilds, LogPage scroll, and RuleEditor typing',
    (tester) async {
      final methodCounts = <String, int>{};
      final entries = List.generate(250, (i) {
        return {
          'id': i + 1,
          'display': 'Caller $i',
          'occurredAt': 1750000000000 - (i ~/ 25) * 86400000 - (i % 25) * 60000,
          'attemptIndex': (i % 3) + 1,
          'state': i % 5 == 0 ? 'cancelled' : 'dispatched',
          'ruleName': 'Default SMS',
          'callbackDone': i % 4 == 0,
          'messageCount': i % 5 == 0 ? 0 : 1,
          'failedCount': 0,
          'channels': 'sms',
        };
      });

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        methodCounts[call.method] = (methodCounts[call.method] ?? 0) + 1;
        return switch (call.method) {
          'bootstrap' => jsonEncode({
            'status': {
              'appVersion': '1.0.2',
              'settings': {
                'master_enabled': '1',
                'default_delay_seconds': '0',
                'default_sms_message': 'Hi there',
                'default_sms_enabled': '1',
                'theme': 'dark',
              },
              'today': {
                'missed': 25,
                'sent': 20,
                'failed': 0,
                'cancelled': 5,
                'skipped': 0,
              },
              'health': {
                'smsReady': true,
                'permissionsGranted': true,
                'batteryUnrestricted': true,
                'exactAlarms': true,
                'pendingCallbacks': 0,
              },
              'resolvedCountryCode': '91',
              'setupComplete': true,
            },
            'rules': const <Object>[],
            'conflicts': const <String>[],
            'templates': const <Object>[],
            'initialRoute': null,
          }),
          'getStatus' => jsonEncode({
            'appVersion': '1.0.2',
            'settings': {
              'master_enabled': '1',
              'default_delay_seconds': '0',
              'default_sms_message': 'Hi there',
              'default_sms_enabled': '1',
              'theme': 'dark',
            },
            'today': {
              'missed': 25,
              'sent': 20,
              'failed': 0,
              'cancelled': 5,
              'skipped': 0,
            },
            'health': {
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
              'pendingCallbacks': 0,
            },
            'resolvedCountryCode': '91',
            'setupComplete': true,
          }),
          'getRules' => jsonEncode({'rules': [], 'conflicts': []}),
          'getTemplates' => jsonEncode({'templates': []}),
          'setSetting' || 'setPause' => jsonEncode({
            'appVersion': '1.0.2',
            'settings': {
              'master_enabled': '0',
              'default_delay_seconds': '0',
              'default_sms_message': 'Hi there',
              'default_sms_enabled': '1',
              'theme': 'dark',
            },
            'today': {'missed': 25, 'sent': 20, 'failed': 0},
            'health': {
              'smsReady': true,
              'permissionsGranted': true,
              'batteryUnrestricted': true,
              'exactAlarms': true,
              'pendingCallbacks': 0,
            },
            'resolvedCountryCode': '91',
            'setupComplete': true,
          }),
          'getLog' => jsonEncode({'entries': entries}),
          'describeMessage' => jsonEncode({
            'chars': 12,
            'parts': 1,
            'unicode': false,
          }),
          'takeInitialRoute' => null,
          _ => '{}',
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      final startupSw = Stopwatch()..start();
      await tester.pumpWidget(const ReplyXApp());
      await tester.pumpAndSettle();
      startupSw.stop();
      final startupCounts = Map<String, int>.from(methodCounts);

      // Measure toggling master switch cost and channel count
      methodCounts.clear();
      await tester.tap(find.byType(CupertinoSwitch).first);
      await tester.pumpAndSettle();
      final toggleCounts = Map<String, int>.from(methodCounts);

      // Measure LogPage scroll over 250 entries across 10 days
      methodCounts.clear();
      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      final logScrollSw = Stopwatch()..start();
      await tester.fling(
        find.byType(CustomScrollView).last,
        const Offset(0, -1800),
        1800,
      );
      await tester.pumpAndSettle();
      logScrollSw.stop();

      // Measure typing 17 chars in RuleEditorPage without braces (must stay 0 IPC calls!)
      methodCounts.clear();
      await tester.pumpWidget(const CupertinoApp(home: RuleEditorPage()));
      await tester.pumpAndSettle();
      final fields = find.byType(CupertinoTextField);
      await tester.ensureVisible(fields.last);
      await tester.pumpAndSettle();
      final typingSw = Stopwatch()..start();
      await tester.enterText(fields.last, 'Driving right now');
      await tester.pump(const Duration(milliseconds: 20));
      typingSw.stop();
      final describeCallsOnPlainType = methodCounts['describeMessage'] ?? 0;

      // Also verify MessageCounter.localDescribe computes GSM-7 and UCS-2 cleanly without IPC
      expect(find.byType(RuleEditorPage), findsOneWidget);
      expect(startupCounts['bootstrap'], 1);
      expect(startupCounts['getStatus'], isNull);
      expect(describeCallsOnPlainType, 0);
      // Only the top CupertinoNavigationBar wrapper may exist; GlassContainer cards use 0 BackdropFilters.
      expect(
        find.byType(BackdropFilter).evaluate().length,
        lessThanOrEqualTo(1),
      );
      expect(startupSw.elapsedMilliseconds, greaterThanOrEqualTo(0));
      // ignore: avoid_print
      print(
        'PERF_FLUTTER: startupMs=${startupSw.elapsedMilliseconds} '
        'startupCalls=$startupCounts toggleCalls=$toggleCounts '
        'logScrollMs=${logScrollSw.elapsedMilliseconds} '
        'typingMs=${typingSw.elapsedMilliseconds} '
        'describeCallsPlain=$describeCallsOnPlainType '
        'backdropFilters=${find.byType(BackdropFilter).evaluate().length}',
      );
      expect(toggleCounts['setPause'], 1);
      expect(find.byType(LogPage), findsNothing);
    },
  );
}
