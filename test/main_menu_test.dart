import 'dart:io';

import 'package:angoon/notebook.dart';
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
    await settings.save();
    final restored = ListPreferences();
    await restored.load(dir.path);
    expect(restored.order, NoteOrder.recent);
    expect(restored.excerpts, isFalse);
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
