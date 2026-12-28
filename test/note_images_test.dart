import 'dart:io';

import 'package:angoon/editor.dart';
import 'package:angoon/note_images.dart';
import 'package:angoon/note_store.dart';
import 'package:angoon/notes.dart';
import 'package:angoon/reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory root;
  late NoteImages images;
  late Uint8List png;
  setUp(() {
    root = Directory.systemTemp.createTempSync('angoon-images-');
    images = NoteImages(root);
    png = File('assets/branding/angoon.png').readAsBytesSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'Relative links, Unicode, duplicate protection and notebook boundaries',
    () async {
      expect(
        await images.insert('chien.md', 'labrador', png),
        '![labrador](image/labrador.png)',
      );
      const note = 'a/b/chien.md';
      final link = await images.insert(note, 'Été 2.png', png);
      expect(link, '![Été 2](../../image/%C3%89t%C3%A9%202.png)');
      expect(
        await images.read(note, Uri.parse('../../image/%C3%89t%C3%A9%202.png')),
        png,
      );
      await expectLater(
        images.insert(note, 'labrador', Uint8List(0)),
        throwsFormatException,
      );
      expect(
        await images.read('chien.md', Uri.parse('image/labrador.png')),
        png,
      );
      for (final value in [
        '',
        '..',
        '../bad',
        'file:name',
        'a/b',
        'a]',
        'NUL',
        'a\\b',
      ]) {
        expect(() => imageName(value), throwsFormatException);
      }
      for (final path in [
        '../image/labrador.png',
        '/image/labrador.png',
        'file:///image/labrador.png',
        'https://example.org/image/labrador.png',
        'image/../private.png',
      ]) {
        expect(await images.read('chien.md', Uri.parse(path)), isNull);
      }
      expect(await NoteStore(root).read(), isEmpty);
    },
  );

  test('Image storage rejects symbolic links', () async {
    final outside = Directory('${root.path}/outside')..createSync();
    final link = Link('${root.path}/image')..createSync(outside.path);
    await expectLater(images.insert('a.md', 'bad', png), throwsFormatException);
    expect(outside.listSync(), isEmpty);
    link.deleteSync();
    Directory(link.path).createSync();
    final target = File('${outside.path}/photo.png')..writeAsBytesSync(png);
    Link('${link.path}/photo.png').createSync(target.path);
    expect(await images.read('a.md', Uri.parse('image/photo.png')), isNull);
    await expectLater(
      images.insert('a.md', 'photo', png),
      throwsFormatException,
    );
    expect(target.readAsBytesSync(), png);
  }, skip: Platform.isWindows);

  void clipboard(Uint8List? bytes) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final channel = MethodChannel(
      Platform.isLinux ? 'angoon/linux' : 'angoon/storage',
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'clipboardImage');
      return bytes;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Future<void> paste(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (int i = 0; i < 150 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(ready(), isTrue);
    await tester.pumpAndSettle();
  }

  testWidgets('Paste at selection, cancel, insert, preview and zoom', (
    tester,
  ) async {
    clipboard(png);
    final file = File('${root.path}/chien.md')..writeAsStringSync('a dog b');
    final store = NoteStore(root);
    await tester.pumpWidget(
      MaterialApp(home: NoteEditor(store, Note.parse('chien.md', 'a dog b'))),
    );
    await tester.pumpAndSettle();
    final text = tester.widget<TextField>(find.byType(TextField)).controller!;
    text.selection = const TextSelection(baseOffset: 2, extentOffset: 5);
    await paste(tester);
    await waitFor(
      tester,
      () => find.text('Insert image').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(text.text, 'a dog b');
    expect(Directory('${root.path}/image').existsSync(), isFalse);
    await paste(tester);
    await waitFor(
      tester,
      () => find.text('Insert image').evaluate().isNotEmpty,
    );
    await tester.enterText(find.byType(TextField).last, 'labrador');
    await tester.pump();
    await tester.tap(find.text('Insert'));
    await waitFor(tester, () => find.text('Insert image').evaluate().isEmpty);
    expect(text.text, 'a ![labrador](image/labrador.png) b');
    expect(text.selection.extentOffset, text.text.length - 2);
    await tester.pump(const Duration(milliseconds: 350));
    await waitFor(tester, () => file.readAsStringSync() == text.text);
    await tester.pumpWidget(
      MaterialApp(
        home: Reader(
          Note.parse('chien.md', file.readAsStringSync()),
          store: store,
        ),
      ),
    );
    await waitFor(tester, () => find.byType(Image).evaluate().isNotEmpty);
    await waitFor(tester, () => tester.getSize(find.byType(Image)).height > 0);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('Android toolbar Paste accepts an image without text', (
    tester,
  ) async {
    clipboard(png);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: NoteEditor(NoteStore(root), Note.parse('dog.md', '')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste'));
    await waitFor(
      tester,
      () => find.text('Insert image').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(root.listSync(), isEmpty);
  });

  testWidgets('Ctrl+V still pastes text', (tester) async {
    clipboard(null);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'hello'} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(home: NoteEditor(NoteStore(root), Note.parse('a.md', ''))),
    );
    await tester.pumpAndSettle();
    await paste(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'hello',
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Ctrl+V falls back to text if image clipboard access fails', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final imageChannel = MethodChannel(
      Platform.isLinux ? 'angoon/linux' : 'angoon/storage',
    );
    messenger.setMockMethodCallHandler(imageChannel, (call) async {
      throw PlatformException(code: 'clipboard', message: 'Clipboard busy');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(imageChannel, null));
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'hello'} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(home: NoteEditor(NoteStore(root), Note.parse('a.md', ''))),
    );
    await tester.pumpAndSettle();
    await paste(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'hello',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
