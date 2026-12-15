import 'package:angoon/git_engine.dart';
import 'package:angoon/merge_page.dart';
import 'package:angoon/native/api/git.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Engine implements MergeEngine {
  _Engine(this.files);
  final List<ConflictFile> files;
  List<MergeChoice>? applied;
  @override
  Future<MergePlan> preview() async => MergePlan(
    branch: 'main',
    localId: 'a',
    remoteId: 'b',
    conflicts: files,
    incoming: ['M Courses.md'],
  );
  @override
  Future<SyncStatus> apply(MergePlan plan, List<MergeChoice> choices) async {
    applied = choices;
    return const SyncStatus(
      branch: 'main',
      changes: [],
      blocked: false,
      ahead: 1,
      behind: 0,
    );
  }
}

void main() {
  const file = ConflictFile(
    path: 'Carnet/Courses.md',
    base: 'base',
    local: 'ici',
    remote: 'là',
    supported: true,
  );
  Future<void> start(WidgetTester t, _Engine engine) async {
    await t.binding.setSurfaceSize(const Size(340, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<SyncStatus>(
              context,
              MaterialPageRoute(builder: (_) => MergePage(engine)),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    await tap(t, 'Ouvrir');
  }

  bool ready(WidgetTester t) =>
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Appliquer'))
          .onPressed !=
      null;
  testWidgets('Pas de présélection, annulation et confirmation explicite', (
    t,
  ) async {
    final engine = _Engine([
      file,
      const ConflictFile(
        path: 'Rêve.md',
        base: 'base',
        local: 'abc',
        supported: true,
      ),
    ]);
    await start(t, engine);
    expect(
      t
          .widgetList<ChoiceChip>(find.byType(ChoiceChip))
          .where((c) => c.selected),
      isEmpty,
    );
    await tap(t, 'Courses.md');
    expect(find.text('Carnet/Courses.md'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, 'Local');
    expect(ready(t), isFalse);
    await tap(t, 'Supprimer');
    expect(ready(t), isTrue);
    await tap(t, 'Annuler');
    expect(engine.applied, isNull);
    await tap(t, 'Ouvrir');
    expect(ready(t), isFalse);
    await tap(t, 'Distant');
    await tap(t, 'Conserver');
    await tap(t, 'Appliquer');
    expect(engine.applied, isNull);
    await tap(t, 'Créer le commit');
    expect(engine.applied!.map((c) => c.side), ['remote', 'local']);
  });
  testWidgets('Fusion manuelle conservée en brouillon', (t) async {
    final engine = _Engine([file]);
    await start(t, engine);
    await tap(t, 'Fusionner');
    await t.enterText(find.byType(TextField), 'ensemble');
    final use = find.text('Utiliser comme point de départ').first;
    await t.ensureVisible(use);
    await t.pumpAndSettle();
    await t.tap(use);
    await t.pumpAndSettle();
    await tap(t, 'Annuler');
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'ensemble',
    );
    await t.ensureVisible(find.text('Valider ce brouillon'));
    await t.pumpAndSettle();
    await tap(t, 'Valider ce brouillon');
    expect(engine.applied, isNull);
    await tap(t, 'Appliquer');
    await tap(t, 'Créer le commit');
    expect(engine.applied!.single.text, 'ensemble');
    expect(engine.applied!.single.side, 'manual');
  });
  testWidgets(
    'Un conflit non pris en charge reste visible et bloque la fusion',
    (t) async {
      await start(
        t,
        _Engine([
          file,
          const ConflictFile(path: 'autre.txt', supported: false),
        ]),
      );
      await tap(t, 'Local');
      expect(find.text('autre.txt'), findsOneWidget);
      expect(ready(t), isFalse);
    },
  );
  testWidgets('Divergence sans conflit à confirmer', (t) async {
    final engine = _Engine([]);
    await start(t, engine);
    expect(ready(t), isTrue);
    expect(engine.applied, isNull);
  });
}

Future<void> tap(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}
