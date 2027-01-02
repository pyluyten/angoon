import 'sync_test.dart' show FakeSync;

import 'dart:io';

import 'package:angoon/main.dart';
import 'package:angoon/theme.dart';
import 'package:angoon/list_preferences.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Main menu opens About with the author credit', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Notebook(previewNotes: [])),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    final version = File('pubspec.yaml')
        .readAsLinesSync()
        .singleWhere((line) => line.startsWith('version: '))
        .split(' ')
        .last;
    expect(find.text(version), findsOneWidget);
    expect(find.text('Authors'), findsOneWidget);
    expect(find.text('Pierre-Yves Luyten'), findsOneWidget);
  });

  test('Preferences survive reopening the profile', () async {
    final dir = await Directory.systemTemp.createTemp('angoon-settings-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = ListPreferences();
    await settings.load(dir.path);
    settings.grid = true;
    settings.gistUrl = 'https://example.org/api/gists';
    settings.order = NoteOrder.recent;
    settings.excerpts = false;
    settings.themeMode = ThemeMode.dark;
    settings.accent = Accent.purple;
    await settings.save();
    final restored = ListPreferences();
    await restored.load(dir.path);
    expect(restored.grid, isTrue);
    expect(restored.rememberView, isTrue);
    restored.rememberView = false;
    await restored.save();
    expect(restored.grid, isTrue);
    await restored.load(dir.path);
    expect(restored.grid, isFalse);
    expect(restored.rememberView, isFalse);
    expect(restored.order, NoteOrder.recent);
    expect(restored.gistUrl, 'https://example.org/api/gists');
    expect(restored.excerpts, isFalse);
    expect(restored.themeMode, ThemeMode.dark);
    expect(restored.accent, Accent.purple);
    await File('${dir.path}/list-settings').writeAsString('recent\nfalse\n');
    await restored.load(dir.path);
    expect(restored.rememberView, isTrue);
    expect(restored.grid, isFalse);
    expect(restored.themeMode, ThemeMode.system);
    expect(restored.accent, Accent.teal);
    expect(restored.gistUrl, 'https://api.github.com/gists');
    expect(restored.excerpts, isFalse);
  });

  testWidgets('Cards flow into the shorter column and preserve search', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 720);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final settings = ListPreferences();
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewSettings: settings,
          previewCloned: true,
          previewSync: FakeSync(),
          previewNotes: [
            Note.parse(
              'a.md',
              '# Alpha\n- [x] Done\n- [ ] Next\nOne\nTwo\nThree\nFour',
            ),
            Note.parse('b.md', '# Beta'),
            Note.parse('c.md', '# Charlie'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    final bar = find
        .ancestor(
          of: find.byType(TextField),
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.borderRadius != null,
          ),
        )
        .first;
    final bounds = t.getRect(bar);
    for (final action in ['Grid view', 'Sort notes']) {
      expect(bounds.contains(t.getCenter(find.byTooltip(action))), isTrue);
    }
    final sync = t.getRect(
      find.ancestor(
        of: find.text('Sync'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(sync.left - bounds.right, greaterThanOrEqualTo(8));
    expect(t.view.physicalSize.width - sync.right, greaterThanOrEqualTo(8));
    await t.tap(find.byTooltip('Grid view'));
    await t.pumpAndSettle();
    expect(find.textContaining('☑ Done\n☐ Next'), findsOneWidget);
    final a = t.getTopLeft(find.text('Alpha'));
    final b = t.getTopLeft(find.text('Beta'));
    final c = t.getTopLeft(find.text('Charlie'));
    expect(a.dx, lessThan(b.dx));
    expect(a.dy, b.dy);
    expect(c.dx, b.dx);
    expect(c.dy, greaterThan(b.dy));
    await t.tap(find.text('Charlie'));
    await t.pumpAndSettle();
    expect(find.text('c.md'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Beta');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('List view'));
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    await t.tap(find.byTooltip('Menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remember last view'));
    await t.pumpAndSettle();
    expect(settings.rememberView, isFalse);
  });

  testWidgets('Theme follows settings and system changes', (tester) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const Angoon());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('About'), findsNothing);
    Brightness current() =>
        Theme.of(tester.element(find.byType(AlertDialog))).brightness;
    Future<void> choose(String label) async {
      await tester.tap(find.byType(DropdownButtonFormField<ThemeMode>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Color primary() =>
        Theme.of(tester.element(find.byType(AlertDialog))).colorScheme.primary;
    final original = primary();
    await tester.tap(find.byType(DropdownButtonFormField<Accent>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Red').last);
    await tester.pumpAndSettle();
    expect(primary(), isNot(original));
    expect(
      primary(),
      angoonTheme(Brightness.light, accent: Accent.red).colorScheme.primary,
    );
    await choose('Dark');
    expect(
      primary(),
      angoonTheme(Brightness.dark, accent: Accent.red).colorScheme.primary,
    );
    expect(current(), Brightness.dark);
    await choose('Light');
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(current(), Brightness.light);
    await choose('Auto (system)');
    expect(current(), Brightness.dark);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(current(), Brightness.light);
  });

  testWidgets('Sorting and drawer navigation on small screens', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 660);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewNotes: [
            Note.parse('z.md', '# Zulu\ntexte', modified: 3),
            Note.parse('a.md', '# Alpha\ntexte', modified: 2),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final order in [
      NoteOrder.descending,
      NoteOrder.oldest,
      NoteOrder.recent,
      NoteOrder.ascending,
    ]) {
      await tester.tap(find.byTooltip('Sort notes'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text(order.label)));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Alpha')).dy <
            tester.getTopLeft(find.text('Zulu')).dy,
        order == NoteOrder.ascending || order == NoteOrder.oldest,
      );
    }
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Drawer)).width, closeTo(289, 1));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show excerpts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('texte'), findsNothing);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(330, 330));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  });
}
