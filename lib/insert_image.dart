import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'note_images.dart';

class InsertImageDialog extends StatefulWidget {
  const InsertImageDialog(this.images, this.note, this.png, {super.key});
  final NoteImages images;
  final String note;
  final Uint8List png;

  @override
  State<InsertImageDialog> createState() => _InsertImageState();
}

class _InsertImageState extends State<InsertImageDialog> {
  final name = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> insert() async {
    if (busy || name.text.trim().isEmpty) return;
    setState(() => busy = true);
    try {
      final markdown = await widget.images.insert(
        widget.note,
        name.text,
        widget.png,
      );
      if (mounted) Navigator.pop(context, markdown);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e is FormatException ? e.message : 'Could not save this image.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<String>(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('Insert image'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 120,
            child: Image(
              image: ResizeImage(
                MemoryImage(widget.png),
                width: 480,
                height: 360,
                policy: ResizeImagePolicy.fit,
              ),
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: name,
            autofocus: true,
            autocorrect: false,
            enabled: !busy,
            onChanged: (_) => setState(() => error = null),
            onSubmitted: (_) => insert(),
            decoration: InputDecoration(
              labelText: 'Image name',
              prefixText: 'image/',
              suffixText: '.png',
              errorText: error,
              errorMaxLines: 4,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || name.text.trim().isEmpty ? null : insert,
          child: const Text('Insert'),
        ),
      ],
    ),
  );
}
