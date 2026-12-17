import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:ctm/native.dart';
import 'package:ctm/pages/whatsapp_link_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('arm.sri.cbe/native');

  testWidgets(
    'WhatsAppLinkPage pairs on-device without invite code or server',
    (tester) async {
      String? pairedPhone;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(native, (call) async {
        return switch (call.method) {
          'localWaStatus' => jsonEncode({
            'linked': false,
            'connected': false,
            'status': 'none',
            'jid': '',
            'lastError': '',
          }),
          'bridgeSessionStatus' => jsonEncode({'status': 'none'}),
          'localWaStartPairing' => () {
            pairedPhone = (call.arguments as Map)['phone'] as String?;
            return jsonEncode({'code': 'ABCD-EFGH'});
          }(),
          _ => jsonEncode({'ok': true}),
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(native, null));

      final status = AppStatus.fromJson({
        'appVersion': '1.0.2',
        'settings': {'master_enabled': '1', 'default_country_code': 'auto'},
        'today': {
          'missed': 0,
          'sent': 0,
          'failed': 0,
          'cancelled': 0,
          'skipped': 0,
        },
        'health': {
          'ringsSeen24h': 0,
          'alarmsFired24h': 0,
          'watchdogRestarts24h': 0,
          'startRefusals24h': 0,
        },
        'resolvedCountryCode': '91',
        'bridgeLinked': false,
        'localWaLinked': false,
        'whatsappInstalled': true,
        'accessibilityEnabled': false,
        'setupComplete': true,
      });

      expect(status.whatsappMode, 'local');
      expect(status.localWaLinked, isFalse);

      final controller = AppController();
      controller.adopt(status);

      await tester.pumpWidget(
        AppScope(
          notifier: controller,
          child: const CupertinoApp(home: WhatsAppLinkPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('On-device'), findsOneWidget);
      expect(find.text('Link this phone directly'), findsOneWidget);
      expect(find.text('Invite code (XXXX-XXXX-XXXX)'), findsNothing);

      await tester.enterText(find.byType(CupertinoTextField), '+919876543210');
      await tester.tap(find.text('Get pairing code'));
      await tester.pumpAndSettle();

      expect(pairedPhone, '+919876543210');
      expect(find.text('Enter this in WhatsApp'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('H'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
