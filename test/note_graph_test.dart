import 'package:angoon/note_graph.dart';
import 'package:angoon/notebook.dart';
import 'package:angoon/notes.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('One edge per pair, no ambiguous, self, missing or code references', () {
    final graph = NoteGraph.build([
      Note.parse(
        'a.md',
        '# Alpha\n[[a]] [[B]] [[b.md]] [[missing]] [[c]] `[[d]]`',
      ),
      Note.parse('b.md', '[[Alpha]] [[one/c]]'),
      Note.parse('one/c.md', 'First'),
      Note.parse('two/c.md', 'Second'),
      Note.parse('d.md', 'No links'),
    ]);
    expect(graph.links, 2);
    expect(graph.neighbors, [
      {1},
      {0, 2},
      {1},
      <int>{},
      <int>{},
    ]);
    expect(graph.centers.toSet(), hasLength(5));
  });

  testWidgets('Empty notebook has an explicit empty state', (t) async {
    await t.pumpWidget(const MaterialApp(home: GraphPage([])));
    await t.pumpAndSettle();
    expect(find.text('No notes in this notebook.'), findsOneWidget);
  });

  testWidgets('Wheel and buttons share the full zoom range after fitting', (
    t,
  ) async {
    final notes = List.generate(60, (i) => Note.parse('note$i.md', ''));
    await t.pumpWidget(MaterialApp(home: GraphPage(notes)));
    await t.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    final controller = t
        .widget<InteractiveViewer>(viewer)
        .transformationController!;
    double scale() => controller.value.entry(0, 0);
    final fit = scale();
    expect(fit, lessThan(.5));
    expect(find.text('note0'), findsNothing);

    Future<void> wheel() async {
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: t.getCenter(viewer),
          scrollDelta: const Offset(0, -120),
        ),
      );
      await t.pumpAndSettle();
    }

    for (var i = 0; i < 8; i++) {
      await wheel();
    }
    expect(scale(), closeTo(4, .0001));
    expect(find.text('note0'), findsOneWidget);
    await t.tap(find.byTooltip('Fit graph'));
    await t.pumpAndSettle();
    expect(find.text('note0'), findsNothing);
    await t.tap(find.byTooltip('Zoom in'));
    await t.pumpAndSettle();
    expect(scale(), closeTo(fit * 1.5, .0001));
    for (var i = 0; i < 8; i++) {
      await wheel();
    }
    expect(scale(), closeTo(4, .0001));
  });

  testWidgets('Open a filtered-out note from the graph and retain search', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(340, 620));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Notebook(
          previewNotes: [
            Note.parse('a.md', '# Alpha\n[[b]]'),
            Note.parse('b.md', '# Beta\n[[a]]'),
            Note.parse('c.md', '# Alone'),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Alph');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Graph view'));
    await t.pumpAndSettle();
    expect(find.text('3 notes · 1 link'), findsOneWidget);
    expect(find.text('Alone'), findsOneWidget);
    final target = find.byKey(const ValueKey('b.md'));
    final width = t.getRect(target).width;
    await t.tap(find.byTooltip('Zoom in'));
    await t.pumpAndSettle();
    expect(t.getRect(target).width, greaterThan(width));
    await t.tap(find.byTooltip('Fit graph'));
    await t.pumpAndSettle();
    await t.binding.setSurfaceSize(const Size(920, 600));
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(find.text('b.md'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Alph'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
  });
}
