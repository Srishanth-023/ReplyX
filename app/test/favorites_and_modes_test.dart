import 'dart:async';
import 'dart:convert';

import 'package:ctm/main.dart';
import 'package:ctm/native.dart';
import 'package:ctm/pages/favorites_page.dart';
import 'package:ctm/pages/home_page.dart';
import 'package:ctm/pages/numbers_page.dart';
import 'package:ctm/pages/schedules_page.dart';
import 'package:ctm/pages/templates_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = MethodChannel('arm.sri.cbe/native');

  testWidgets('Home navigates to Templates page and Favorites contact picker', (
    tester,
  ) async {
    String? savedFavoriteNumber;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getTemplates' => jsonEncode({
          'templates': [
            {
              'id': 1,
              'body': 'Driving now, call you soon',
              'modeId': 2,
              'modeName': 'Driving',
              'createdAt': 1000,
            },
          ],
        }),
        'getModes' => jsonEncode({
          'activeModeId': 0,
          'modes': [
            {
              'id': 2,
              'name': 'Driving',
              'templateId': 1,
              'templateBody': 'Driving now, call you soon',
            },
          ],
        }),
        'getFavorites' => jsonEncode({
          'favorites': savedFavoriteNumber == null
              ? []
              : [
                  {
                    'id': 10,
                    'e164': savedFavoriteNumber,
                    'pretty': '+1 212-555-0199',
                    'displayName': 'Alex',
                    'messages': [],
                  },
                ],
        }),
        'getContacts' => jsonEncode({
          'granted': true,
          'contacts': [
            {
              'name': 'Alex',
              'e164': '12125550199',
              'pretty': '+1 212-555-0199',
            },
          ],
        }),
        'saveFavorite' => () {
          savedFavoriteNumber = (call.arguments as Map)['number'] as String?;
          return jsonEncode({
            'id': 10,
            'favorites': [
              {
                'id': 10,
                'e164': savedFavoriteNumber,
                'pretty': '+1 212-555-0199',
                'displayName': 'Alex',
                'messages': [],
              },
            ],
          });
        }(),
        'getStatus' => jsonEncode({
          'settings': {'master_enabled': '1', 'default_sms_message': 'Hi'},
          'today': {'missed': 0, 'sent': 0, 'failed': 0},
          'health': {},
          'setupComplete': true,
          'favoritesCount': savedFavoriteNumber == null ? 0 : 1,
          'templatesCount': 1,
        }),
        _ => jsonEncode({'ok': true}),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final status = AppStatus.fromJson({
      'appVersion': '1.0.2',
      'settings': {'master_enabled': '1', 'default_sms_message': 'Hi'},
      'today': {'missed': 0, 'sent': 0, 'failed': 0},
      'health': {},
      'setupComplete': true,
      'favoritesCount': 0,
      'templatesCount': 1,
    });
    final controller = AppController();
    controller.adopt(status);
    controller.adoptTemplates([
      const MessageTemplate(
        id: 1,
        body: 'Driving now, call you soon',
        createdAt: 1000,
        modeId: 2,
        modeName: 'Driving',
      ),
    ]);

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: CupertinoApp(
          home: HomePage(onOpenTab: (_) {}, onOpenLog: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Template body is NOT directly listed on Home; clicking Templates opens TemplatesPage.
    expect(find.text('Driving now, call you soon'), findsNothing);
    // Templates now lives in Settings; open it directly.
    unawaited(
      Navigator.of(
        tester.element(find.byType(HomePage)),
      ).push(CupertinoPageRoute<void>(builder: (_) => const TemplatesPage())),
    );
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(find.byType(TemplatesPage), findsOneWidget);
    expect(find.text('Driving now, call you soon'), findsOneWidget);
    expect(find.text('Mode: Driving'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    final favTile = find.text('Favorites');
    await tester.scrollUntilVisible(favTile, 200);
    await tester.pumpAndSettle();
    await tester.tap(favTile);
    await tester.pumpAndSettle();

    expect(find.byType(FavoritesPage), findsOneWidget);
    await tester.tap(find.text('Add a favorite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From Contacts'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();

    expect(savedFavoriteNumber, '12125550199');
    expect(find.byType(FavoriteDetailPage), findsOneWidget);
  });

  testWidgets('Home opens SchedulesPage and NumbersPage adds via Contacts', (
    tester,
  ) async {
    String? addedListNumber;
    String? addedListNote;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getRules' => jsonEncode({'rules': [], 'conflicts': []}),
        'getTemplates' => '{"templates": []}',
        'getNumberList' => jsonEncode({'numbers': []}),
        'getContacts' => jsonEncode({
          'granted': true,
          'contacts': [
            {'name': 'Sam', 'e164': '12125550123', 'pretty': '+1 212-555-0123'},
          ],
        }),
        'addNumber' => () {
          final args = call.arguments as Map;
          addedListNumber = args['number'] as String?;
          addedListNote = args['note'] as String?;
          return jsonEncode({
            'numbers': [
              {
                'id': 1,
                'e164': addedListNumber,
                'pretty': '+1 212-555-0123',
                'note': addedListNote,
              },
            ],
          });
        }(),
        _ => jsonEncode({'ok': true}),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final status = AppStatus.fromJson({
      'appVersion': '1.0.2',
      'settings': {'master_enabled': '1', 'list_mode': 'blocklist'},
      'today': {'missed': 0, 'sent': 0, 'failed': 0},
      'health': {},
      'setupComplete': true,
    });
    final controller = AppController();
    controller.adopt(status);

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: CupertinoApp(
          home: HomePage(onOpenTab: (_) {}, onOpenLog: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final schedTile = find.text('Schedules');
    await tester.scrollUntilVisible(schedTile.last, 200);
    await tester.pumpAndSettle();
    await tester.tap(schedTile.last);
    await tester.pumpAndSettle();
    expect(find.byType(SchedulesPage), findsOneWidget);
    expect(find.text('Add schedule'), findsOneWidget);
  });

  testWidgets('NumbersPage adds via Contacts', (tester) async {
    String? addedListNumber;
    String? addedListNote;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(native, (call) async {
      return switch (call.method) {
        'getNumberList' => jsonEncode({'numbers': []}),
        'getContacts' => jsonEncode({
          'granted': true,
          'contacts': [
            {'name': 'Sam', 'e164': '12125550123', 'pretty': '+1 212-555-0123'},
          ],
        }),
        'addNumber' => () {
          final args = call.arguments as Map;
          addedListNumber = args['number'] as String?;
          addedListNote = args['note'] as String?;
          return jsonEncode({
            'numbers': [
              {
                'id': 1,
                'e164': addedListNumber,
                'pretty': '+1 212-555-0123',
                'note': addedListNote,
              },
            ],
          });
        }(),
        _ => jsonEncode({'ok': true}),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));

    final status = AppStatus.fromJson({
      'appVersion': '1.0.2',
      'settings': {'master_enabled': '1', 'list_mode': 'blocklist'},
      'today': {'missed': 0, 'sent': 0, 'failed': 0},
      'health': {},
      'setupComplete': true,
    });
    final controller = AppController();
    controller.adopt(status);

    await tester.pumpWidget(
      AppScope(
        notifier: controller,
        child: const CupertinoApp(home: NumbersPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Add from Contacts'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add from Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sam'));
    await tester.pumpAndSettle();

    expect(addedListNumber, '12125550123');
    expect(addedListNote, 'Sam');
  });
}
