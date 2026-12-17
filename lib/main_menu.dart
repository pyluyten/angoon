import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'list_preferences.dart';
import 'repositories.dart';
import 'theme.dart';

class _AngoonIcon extends StatelessWidget {
  const _AngoonIcon(this.size);
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .22),
    child: Image.asset(
      'assets/branding/angoon.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    ),
  );
}

class NoteToolbar extends StatelessWidget {
  const NoteToolbar({
    super.key,
    required this.search,
    required this.onChanged,
    required this.order,
    required this.onOrder,
    this.sync,
    this.focus,
    this.onSubmit,
  });
  final TextEditingController search;
  final ValueChanged<String> onChanged;
  final NoteOrder order;
  final ValueChanged<NoteOrder> onOrder;
  final VoidCallback? sync;
  final FocusNode? focus;
  final ValueChanged<String>? onSubmit;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 4, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Menu',
            onPressed: Scaffold.of(context).openDrawer,
            icon: const Icon(Icons.menu),
          ),
          Expanded(
            child: TextField(
              controller: search,
              focusNode: focus,
              onChanged: onChanged,
              onSubmitted: onSubmit,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 13,
                  horizontal: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(26),
                  borderSide: BorderSide.none,
                ),
                hintText: 'Search',
                hintMaxLines: 1,
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          search.clear();
                          onChanged('');
                        },
                      ),
              ),
            ),
          ),
          PopupMenuButton<NoteOrder>(
            tooltip: 'Sort notes',
            icon: const Icon(Icons.sort),
            initialValue: order,
            onSelected: onOrder,
            itemBuilder: (_) => [
              for (final o in NoteOrder.values)
                CheckedPopupMenuItem(
                  value: o,
                  checked: order == o,
                  child: Text(o.label),
                ),
            ],
          ),
          if (sync != null)
            TextButton(onPressed: sync, child: const Text('Sync')),
        ],
      ),
    );
  }
}

class MainMenu extends StatelessWidget {
  const MainMenu({
    super.key,
    required this.books,
    required this.active,
    required this.preferences,
    required this.changed,
    this.clone,
    this.repositories = const [],
    this.assist,
    this.remove,
    this.open,
  });
  final Map<String, VoidCallback> books;
  final String active;
  final ListPreferences preferences;
  final VoidCallback changed;
  final Iterable<String> repositories;
  final ValueChanged<String>? assist, remove;
  final VoidCallback? clone, open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void choose(VoidCallback callback) {
      Scaffold.of(context).closeDrawer();
      callback();
    }

    return Drawer(
      width: (MediaQuery.sizeOf(context).width * .85).clamp(0, 380),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 22, 10, 30),
              child: Row(
                children: [
                  const _AngoonIcon(40),
                  const SizedBox(width: 14),
                  Text('Angoon', style: theme.textTheme.headlineSmall),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 0, 10),
              child: Text(
                'Notebooks',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            for (final entry in books.entries)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                selected: entry.key == active,
                selectedTileColor: theme.colorScheme.secondaryContainer,
                leading: Icon(
                  repositories.contains(entry.key) || entry.key == legacyBook
                      ? Icons.account_tree_outlined
                      : Icons.book_outlined,
                ),
                title: Text(
                  bookLabel(entry.key),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: repositories.contains(entry.key) && assist != null
                    ? PopupMenuButton<String>(
                        tooltip: 'Options for ${bookLabel(entry.key)}',
                        onSelected: (action) => choose(
                          () => (action == 'assist' ? assist! : remove!)(
                            entry.key,
                          ),
                        ),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'assist',
                            child: Text('Git setup'),
                          ),
                          if (remove != null)
                            const PopupMenuItem(
                              value: 'remove',
                              child: Text('Remove from this device'),
                            ),
                        ],
                      )
                    : entry.key == active
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => choose(entry.value),
              ),
            if (clone != null)
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(
                  repositories.isEmpty
                      ? 'Clone a repository'
                      : 'Add Git repository',
                ),
                subtitle: const Text('GitHub · GitLab · SSH'),
                onTap: () => choose(clone!),
              ),
            if (open != null)
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('Open folder'),
                onTap: () => choose(open!),
              ),
            const Divider(height: 36),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Settings'),
              onTap: () => choose(() {
                showDialog<void>(
                  context: context,
                  useRootNavigator: false,
                  builder: (ctx) => StatefulBuilder(
                    builder: (ctx, update) => AlertDialog(
                      title: const Text('Settings'),
                      scrollable: true,
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<ThemeMode>(
                            initialValue: preferences.themeMode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Theme',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: ThemeMode.system,
                                child: Text('Auto (system)'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.light,
                                child: Text('Light'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.dark,
                                child: Text('Dark'),
                              ),
                            ],
                            onChanged: (mode) {
                              if (mode == null ||
                                  mode == preferences.themeMode) {
                                return;
                              }
                              update(() => preferences.themeMode = mode);
                              changed();
                            },
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<Accent>(
                            initialValue: preferences.accent,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Accent color',
                            ),
                            items: [
                              for (final accent in Accent.values)
                                DropdownMenuItem(
                                  value: accent,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.circle,
                                        color: accent.color,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(accent.label),
                                    ],
                                  ),
                                ),
                            ],
                            onChanged: (accent) {
                              if (accent == null ||
                                  accent == preferences.accent) {
                                return;
                              }
                              update(() => preferences.accent = accent);
                              changed();
                            },
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Show excerpts'),
                            value: preferences.excerpts,
                            onChanged: (value) {
                              update(() => preferences.excerpts = value);
                              changed();
                            },
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('About'),
              onTap: () => choose(() => _showAbout(context)),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showAbout(BuildContext context) async {
  final manifest = await rootBundle.loadString('pubspec.yaml');
  final version = RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(manifest)?.group(1);
  if (!context.mounted) return;
  showAboutDialog(
    context: context,
    applicationName: 'Angoon',
    applicationVersion: version,
    applicationIcon: const _AngoonIcon(56),
    children: const [
      Text('Offline Markdown notebook with manual Git sync.'),
      SizedBox(height: 16),
      Text('Authors', style: TextStyle(fontWeight: FontWeight.bold)),
      Text('Pierre-Yves Luyten'),
    ],
  );
}

Future<void> savePreferences(
  BuildContext context,
  ListPreferences preferences,
) async {
  try {
    await preferences.save();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save preferences.')),
      );
    }
  }
}
