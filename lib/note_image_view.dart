import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'note_images.dart';

class NoteImage extends StatefulWidget {
  const NoteImage(this.images, this.note, this.uri, this.alt, {super.key});
  final NoteImages images;
  final String note;
  final Uri uri;
  final String alt;
  @override
  State<NoteImage> createState() => _NoteImageState();
}

class _NoteImageState extends State<NoteImage> {
  late Future<Uint8List?> bytes = load();
  Future<Uint8List?> load() => widget.images.read(widget.note, widget.uri);
  @override
  void didUpdateWidget(NoteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri ||
        oldWidget.note != widget.note ||
        oldWidget.images.root.path != widget.images.root.path) {
      bytes = load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: bytes,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox(height: 32);
      }
      final data = snapshot.data;
      if (data == null) return Text(widget.alt);
      Widget picture(int size) => Image(
        image: ResizeImage(
          MemoryImage(data),
          width: size,
          height: size,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.contain,
        semanticLabel: widget.alt,
        errorBuilder: (_, _, _) => Text(widget.alt),
      );
      return GestureDetector(
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(widget.alt)),
              body: SafeArea(
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Center(child: picture(3072)),
                ),
              ),
            ),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 500),
          child: picture(1440),
        ),
      );
    },
  );
}
