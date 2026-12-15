import 'dart:io';

import 'package:angoon/main.dart';
import 'package:angoon/theme.dart';
import 'package:angoon/list_preferences.dart';
import 'package:angoon/notes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Les préférences survivent à la réouverture du profil', () async {
    final dir = await Directory.systemTemp.createTemp('angoon-settings-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = ListPreferences();
    await settings.load(dir.path);
    settings.order = NoteOrder.recent;
    settings.excerpts = false;
    settings.themeMode = ThemeMode.dark;
    settings.accent = Accent.purple;
    await settings.save();
    final restored = ListPreferences();
    await restored.load(dir.path);
    expect(restored.order, NoteOrder.recent);
    expect(restored.excerpts, isFalse);
    expect(restored.themeMode, ThemeMode.dark);
    expect(restored.accent, Accent.purple);
    await File('${dir.path}/list-settings').writeAsString('recent\nfalse\n');
    await restored.load(dir.path);
    expect(restored.themeMode, ThemeMode.system);
    expect(restored.accent, Accent.teal);
    expect(restored.excerpts, isFalse);
  });

  testWidgets('Le thème suit les paramètres puis le système', (tester) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const Angoon());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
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
    await choose('Sombre');
    expect(
      primary(),
      angoonTheme(Brightness.dark, accent: Accent.red).colorScheme.primary,
    );
    expect(current(), Brightness.dark);
    await choose('Clair');
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(current(), Brightness.light);
    await choose('Auto (système)');
    expect(current(), Brightness.dark);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(current(), Brightness.light);
  });

  testWidgets('Tri et navigation depuis le tiroir sur petit écran', (
    tester,
  ) async {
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
      await tester.tap(find.byTooltip('Trier les notes'));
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
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Afficher les extraits'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('texte'), findsNothing);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(330, 330));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  });
}
