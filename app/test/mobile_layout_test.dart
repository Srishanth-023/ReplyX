import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('cc.ubermensch.ctm/native');
  const android = TargetPlatformVariant({TargetPlatform.android});

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getStatus' => jsonEncode({
          'settings': {
            'default_sms_message': 'I will call you back.',
            'master_enabled': '1',
            'default_delay_seconds': '60',
          },
          'today': {'missed': 1234, 'sent': 1234, 'failed': 1234},
          'health': {},
          'setupComplete': true,
        }),
        'getRules' => jsonEncode({
          'rules': [
            {'id': 1, 'enabled': false, 'timeStart': 540, 'timeEnd': 1020},
          ],
        }),
        'getTemplates' => '{"templates": []}',
        'getLog' => '{"entries": []}',
        'takeInitialRoute' => null,
        _ => throw MissingPluginException(call.method),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));
  });

  for (final size in [const Size(320, 600), const Size(900, 700)]) {
    testWidgets('home and log fit at $size with large system text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(const ReplyXApp());
      await tester.pumpAndSettle();

      final context = tester.element(find.text('Auto-reply'));
      final theme = CupertinoTheme.of(context);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(theme.textTheme.textStyle.fontFamily, 'Roboto');
      expect(MediaQuery.textScalerOf(context).scale(16), 32);
      expect(find.text('Waits 1 minute before replying'), findsOneWidget);
      expect(find.text('09:00–17:00'), findsOneWidget);

      await tester.tap(find.text('Log'));
      await tester.pumpAndSettle();
      expect(find.text('1234'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    }, variant: android);
  }

  testWidgets('template actions stay reachable above a landscape keyboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 320);
    tester.view.padding = const FakeViewPadding(left: 28);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const ReplyXApp());
    await tester.pumpAndSettle();
    final template = find.text('Add template');
    await tester.ensureVisible(template);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(template).dx, greaterThan(28));
    await tester.tap(template);
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    final save = find.text('Save template only');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(save).dy, lessThanOrEqualTo(160));
    expect(tester.takeException(), isNull);
  }, variant: android);
}
