import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'markdown_controller.dart';

class DesktopShortcuts extends StatelessWidget {
  const DesktopShortcuts({
    super.key,
    required this.child,
    this.autofocus = false,
    this.create,
    this.close,
    this.save,
  });
  final Widget child;
  final bool autofocus;
  final VoidCallback? create, close, save;

  @override
  Widget build(BuildContext context) {
    if (!MarkdownController.desktop(context)) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.f1,
          includeRepeats: false,
        ): () =>
            showHelp(context),
        const SingleActivator(
          LogicalKeyboardKey.keyN,
          control: true,
          includeRepeats: false,
        ): ?create,
        const SingleActivator(
          LogicalKeyboardKey.keyW,
          control: true,
          includeRepeats: false,
        ): ?close,
        const SingleActivator(
          LogicalKeyboardKey.keyS,
          control: true,
          includeRepeats: false,
        ): ?save,
      },
      child: Focus(autofocus: autofocus, skipTraversal: true, child: child),
    );
  }

  void showHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Keyboard shortcuts'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (keys, action) in const [
              ('Ctrl+N', 'New note'),
              ('Ctrl+S', 'Save now'),
              ('Ctrl+W', 'Close note and return home'),
              ('Ctrl+F', 'Find in note'),
              ('F1', 'Show this help'),
              ('Tab', 'Fold or unfold a heading'),
              ('Tab', 'Align table and move to next cell'),
              ('Shift+Tab', 'Previous table cell'),
              ('Alt+← / →', 'Move column or cycle task state'),
              ('Alt+↑ / ↓', 'Move list item or table row'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 116,
                      child: Text(
                        keys,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    Expanded(child: Text(action)),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
