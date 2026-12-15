import 'package:material_ui/material_ui.dart';

import 'notebook.dart';
import 'note_store.dart';
import 'notes.dart';
import 'list_preferences.dart';
import 'theme.dart';

/// Exercise the phone's real list and reader with the current in-memory
/// notebook. Keep navigation, search and theme independent of the desktop.
class MobilePreview extends StatefulWidget {
  const MobilePreview(
    this.notes, {
    super.key,
    this.store,
    required this.cloned,
    this.settings,
    this.onSync,
  });
  final List<Note> notes;
  final NoteStore? store;
  final bool cloned;
  final ListPreferences? settings;
  final Future<void> Function()? onSync;

  @override
  State<MobilePreview> createState() => _MobilePreviewState();
}

class _MobilePreviewState extends State<MobilePreview> {
  Brightness? overrideBrightness;
  @override
  Widget build(BuildContext context) {
    final desktop = Theme.of(context);
    final brightness = overrideBrightness ?? desktop.brightness;
    final dark = brightness == Brightness.dark;
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 390,
        height: 890,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Aperçu mobile',
                      style: desktop.textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: dark ? 'Thème clair' : 'Thème sombre',
                    icon: Icon(
                      dark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                    ),
                    onPressed: () => setState(
                      () => overrideBrightness = dark
                          ? Brightness.light
                          : Brightness.dark,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fermer l’aperçu',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(size: constraints.biggest),
                  child: Theme(
                    data: angoonTheme(
                      brightness,
                      mobilePreview: true,
                      accent: widget.settings?.accent ?? Accent.teal,
                    ),
                    child: Navigator(
                      onGenerateRoute: (_) => MaterialPageRoute<void>(
                        builder: (_) => Notebook(
                          previewNotes: widget.notes,
                          previewStore: widget.store,
                          previewCloned: widget.cloned,
                          previewSettings: widget.settings,
                          previewSync: widget.onSync,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
