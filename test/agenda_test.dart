import 'package:angoon/notes.dart';
import 'package:angoon/reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('angoon/agenda');

  Future<void> menu(WidgetTester tester, TargetPlatform platform) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: Reader(Note.parse('plans.md', '# Plans\n\nCall José ☎️')),
      ),
    );
    await tester.tap(find.byTooltip('Note actions'));
    await tester.pumpAndSettle();
    expect(find.text('Backlinks'), findsOneWidget);
  }

  testWidgets('Android opens a calendar draft without duplicating the title', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? sent;
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await menu(tester, TargetPlatform.android);
    expect(sent, isNull);
    await tester.tap(find.text('Add to agenda'));
    await tester.pumpAndSettle();
    expect(sent?.method, 'addEvent');
    expect(sent?.arguments, {'title': 'Plans', 'description': 'Call José ☎️'});
    expect(find.text('plans.md'), findsOneWidget);
  });

  testWidgets('Missing calendar leaves the note open', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await menu(tester, TargetPlatform.android);
    await tester.tap(find.text('Add to agenda'));
    await tester.pumpAndSettle();
    expect(find.text('No calendar app available.'), findsOneWidget);
    expect(find.text('plans.md'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('No agenda action on $platform', (tester) async {
      await menu(tester, platform);
      expect(find.text('Add to agenda'), findsNothing);
    });
  }
}
