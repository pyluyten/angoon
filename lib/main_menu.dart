import 'share_menu.dart';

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
    required this.preferences,
    required this.changed,
    this.sync,
    this.syncPending = false,
    this.focus,
    this.onSubmit,
  });
  final TextEditingController search;
  final ValueChanged<String> onChanged;
  final ListPreferences preferences;
  final VoidCallback changed;
  final VoidCallback? sync;
  final bool syncPending;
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
            child: Material(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(28),
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        focusNode: focus,
                        onChanged: onChanged,
                        onSubmitted: onSubmit,
                        textInputAction: TextInputAction.search,
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.fromLTRB(16, 14, 0, 14),
                          border: InputBorder.none,
                          hintText: 'Search',
                          hintMaxLines: 1,
                        ),
                      ),
                    ),
                    if (search.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          search.clear();
                          onChanged('');
                        },
                      ),
                    IconButton(
                      tooltip: preferences.grid ? 'List view' : 'Grid view',
                      icon: Icon(
                        preferences.grid
                            ? Icons.view_list_outlined
                            : Icons.grid_view_outlined,
                      ),
                      onPressed: () {
                        preferences.grid = !preferences.grid;
                        changed();
                      },
                    ),
                    PopupMenuButton<NoteOrder>(
                      tooltip: 'Sort notes',
                      icon: const Icon(Icons.swap_vert),
                      initialValue: preferences.order,
                      onSelected: (order) {
                        preferences.order = order;
                        changed();
                      },
                      itemBuilder: (_) => [
                        for (final o in NoteOrder.values)
                          CheckedPopupMenuItem(
                            value: o,
                            checked: preferences.order == o,
                            child: Text(o.label),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (sync != null) ...[
            const SizedBox(width: 8),
            if (syncPending)
              Tooltip(
                message: 'Changes to sync',
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: sync,
                  child: const Text('Sync'),
                ),
              )
            else
              TextButton(onPressed: sync, child: const Text('Sync')),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class MainMenu extends StatelessWidget {
  const MainMenu({
    super.key,
    required this.books,
    this.graph,
    required this.active,
    required this.preferences,
    required this.changed,
    this.clone,
    this.repositories = const [],
    this.assist,
    this.openFolder,
    this.remove,
  });
  final Map<String, VoidCallback> books;
  final String active;
  final ListPreferences preferences;
  final VoidCallback changed;
  final Iterable<String> repositories;
  final ValueChanged<String>? assist, openFolder, remove;
  final VoidCallback? clone, graph;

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
                    ? PopupMenuButton<ValueChanged<String>>(
                        tooltip: 'Options for ${bookLabel(entry.key)}',
                        onSelected: (action) => choose(() => action(entry.key)),
                        itemBuilder: (_) => [
                          if (openFolder != null)
                            PopupMenuItem(
                              value: openFolder,
                              child: const Text('Open in file manager'),
                            ),
                          PopupMenuItem(
                            value: assist,
                            child: const Text('Git setup'),
                          ),
                          if (remove != null)
                            PopupMenuItem(
                              value: remove,
                              child: const Text('Remove from this device'),
                            ),
                        ],
                      )
                    : entry.key == active
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => choose(entry.value),
              ),
            if (graph != null)
              ListTile(
                leading: const Icon(Icons.hub_outlined),
                title: const Text('Graph view'),
                onTap: () => choose(graph!),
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
                            title: const Text('Remember last view'),
                            value: preferences.rememberView,
                            onChanged: (value) {
                              update(() => preferences.rememberView = value);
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
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Gist API URL'),
                            subtitle: Text(preferences.gistUrl),
                            trailing: const Icon(Icons.edit_outlined),
                            onTap: () async {
                              final url = await editGistUrl(
                                ctx,
                                preferences.gistUrl,
                              );
                              if (!ctx.mounted || url == null) return;
                              update(() => preferences.gistUrl = url);
                              changed();
                            },
                          ),
                          if (preferences.gistStore case final store?)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Gist access token'),
                              trailing: const Icon(Icons.key_outlined),
                              onTap: () => manageGistToken(
                                ctx,
                                preferences.gistUrl,
                                store,
                              ),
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
