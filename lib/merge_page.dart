import 'package:material_ui/material_ui.dart';

import 'git_engine.dart';
import 'markdown_controller.dart';
import 'native/api/git.dart';

class MergePage extends StatefulWidget {
  const MergePage(this.engine, {super.key});
  final MergeEngine engine;
  @override
  State<MergePage> createState() => _MergePageState();
}

class _MergePageState extends State<MergePage> {
  late final Future<MergePlan> preview = widget.engine.preview();
  final choices = <int, MergeChoice>{};
  final drafts = <int, String>{};
  bool applying = false;
  String? error;

  Future<void> apply(MergePlan plan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create merge commit?'),
        content: Text(
          'Angoon will apply your choices and all non-conflicting changes to ${plan.branch}. Select Push changes afterward to send the merge.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Review'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Create commit'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      applying = true;
      error = null;
    });
    try {
      final result = await widget.engine.apply(plan, [
        for (var i = 0; i < plan.conflicts.length; i++) choices[i]!,
      ]);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          applying = false;
          error = e.toString();
        });
      }
    }
  }

  Future<void> detail(int i, ConflictFile file, bool edit) async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => _Versions(file, edit: edit, draft: drafts[i]),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      drafts[i] = result;
      choices[i] = MergeChoice(path: file.path, side: 'manual', text: result);
    });
  }

  Widget row(int i, ConflictFile file) {
    final both = file.local != null && file.remote != null;
    final info = !file.supported
        ? 'Unsupported conflict'
        : file.local == null
        ? 'Deleted on this device'
        : file.remote == null
        ? 'Deleted on the server'
        : file.base == null
        ? 'Created on both sides'
        : 'Modified on both sides';
    final selected = choices[i]?.side;
    Widget option(String id, String label) => ChoiceChip(
      label: Text(label),
      selected: selected == id,
      onSelected: applying
          ? null
          : (value) {
              if (id == 'manual') {
                detail(i, file, true);
                return;
              }
              setState(() {
                if (value) {
                  choices[i] = MergeChoice(path: file.path, side: id, text: '');
                } else {
                  choices.remove(i);
                }
              });
            },
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              file.path.split('/').last,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(info),
            trailing: const Icon(Icons.chevron_right),
            onTap: applying ? null : () => detail(i, file, false),
          ),
          if (file.supported)
            Wrap(
              spacing: 8,
              children: [
                if (both) ...[
                  option('local', 'Local'),
                  option('remote', 'Remote'),
                  option('manual', 'Merge'),
                ] else ...[
                  option(file.local == null ? 'remote' : 'local', 'Keep'),
                  option(file.local == null ? 'local' : 'remote', 'Delete'),
                ],
              ],
            )
          else
            const Text(
              'Merge paused. Check the file path and compare versions to identify the problem.',
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<SyncStatus>(
    canPop: !applying,
    child: Scaffold(
      appBar: AppBar(title: const Text('Merge notes')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: FutureBuilder<MergePlan>(
              future: preview,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: SelectableText(snapshot.error.toString()),
                  );
                }
                if (!snapshot.hasData) return const CircularProgressIndicator();
                final plan = snapshot.requireData;
                final files = plan.conflicts;
                final ready =
                    !applying &&
                    choices.length == files.length &&
                    files.every((f) => f.supported);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            files.isEmpty
                                ? 'Ready to merge without conflicts'
                                : '${choices.length} / ${files.length} conflicts resolved',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (files.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: choices.length / files.length,
                            ),
                            const SizedBox(height: 8),
                            const Text('Tap a file to compare versions.'),
                          ],
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        itemCount: files.length + 1,
                        itemBuilder: (_, i) {
                          if (i < files.length) return row(i, files[i]);
                          return ExpansionTile(
                            initiallyExpanded: files.isEmpty,
                            title: Text(
                              'Remote changes (${plan.incoming.length})',
                            ),
                            children: [
                              for (final path in plan.incoming)
                                ListTile(title: Text(path)),
                            ],
                          );
                        },
                      ),
                    ),
                    if (error != null)
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    if (applying) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: applying
                                  ? null
                                  : () => Navigator.pop(context),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: ready ? () => apply(plan) : null,
                              child: const Text('Apply'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

class _Versions extends StatefulWidget {
  const _Versions(this.file, {required this.edit, this.draft});
  final ConflictFile file;
  final bool edit;
  final String? draft;
  @override
  State<_Versions> createState() => _VersionsState();
}

class _VersionsState extends State<_Versions> {
  late final text = MarkdownController(text: widget.draft);
  final editorFocus = FocusNode();
  final passage = ValueNotifier<String>('');
  String source = 'Local';

  @override
  void dispose() {
    editorFocus.dispose();
    passage.dispose();
    text.dispose();
    super.dispose();
  }

  Future<void> useVersion(String value) async {
    if (text.text == value) return;
    if (text.text.isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace draft?'),
          content: const Text('This version will replace your current text.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }
    text.value = TextEditingValue(
      text: value,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  Widget version(String label, String? value, String? other) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            content(value, other),
          ],
        ),
      ),
    );
  }

  Widget content(String? value, String? other) {
    if (value == null) return const Text('Missing');
    if (value.isEmpty) return const Text('Empty file');
    final theme = Theme.of(context);
    final lines = value.split('\n');
    final comparison = other?.split('\n') ?? [];
    int start = 0, end = 0;
    while (start < lines.length &&
        start < comparison.length &&
        lines[start] == comparison[start]) {
      start++;
    }
    while (end < lines.length - start &&
        end < comparison.length - start &&
        lines[lines.length - 1 - end] ==
            comparison[comparison.length - 1 - end]) {
      end++;
    }
    return SelectableText.rich(
      TextSpan(
        style: const TextStyle(fontFamily: 'monospace'),
        children: [
          for (var i = 0; i < lines.length; i++)
            TextSpan(
              text: '${lines[i]}${i == lines.length - 1 ? '' : '\n'}',
              style: i >= start && i < lines.length - end
                  ? TextStyle(
                      backgroundColor: theme.colorScheme.tertiaryContainer,
                      color: theme.colorScheme.onTertiaryContainer,
                    )
                  : null,
            ),
        ],
      ),
      onSelectionChanged: widget.edit
          ? (selection, _) {
              passage.value = selection.isValid
                  ? selection.textInside(value)
                  : '';
            }
          : null,
    );
  }

  void insertSelection(String part) {
    final selection = text.selection;
    final start = selection.isValid ? selection.start : text.text.length;
    final end = selection.isValid ? selection.end : start;
    text.value = TextEditingValue(
      text: text.text.replaceRange(start, end, part),
      selection: TextSelection.collapsed(offset: start + part.length),
    );
    editorFocus.requestFocus();
  }

  Widget sourcePane() {
    final f = widget.file;
    final sources = {
      'Local': f.local!,
      'Remote': f.remote!,
      if (f.base != null) 'Base': f.base!,
    };
    final value = sources[source]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: [
                for (final name in sources.keys)
                  ButtonSegment(value: name, label: Text(name)),
              ],
              showSelectedIcon: false,
              selected: {source},
              onSelectionChanged: (selected) {
                passage.value = '';
                setState(() => source = selected.single);
              },
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(source),
            primary: false,
            padding: const EdgeInsets.all(10),
            child: content(value, switch (source) {
              'Local' => f.remote,
              'Remote' => f.local,
              _ => f.base,
            }),
          ),
        ),
        TextFieldTapRegion(
          child: ValueListenableBuilder<String>(
            valueListenable: passage,
            builder: (_, part, _) => part.isEmpty
                ? TextButton(
                    onPressed: value.isEmpty ? null : () => useVersion(value),
                    child: const Text('Use as starting point'),
                  )
                : FilledButton.tonalIcon(
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Insert selection'),
                    onPressed: () => insertSelection(part),
                  ),
          ),
        ),
      ],
    );
  }

  Widget mergeEditor(BuildContext context, BoxConstraints size) {
    final wide = size.maxWidth >= 760;
    final showSource = size.maxHeight >= (wide ? 180 : 320);
    return Flex(
      direction: wide ? Axis.horizontal : Axis.vertical,
      children: [
        if (showSource) ...[
          Expanded(child: sourcePane()),
          SizedBox(width: wide ? 16 : 0, height: wide ? 0 : 12),
        ],
        Expanded(
          key: const ValueKey('merge-editor'),
          child: TextField(
            controller: text,
            focusNode: editorFocus,
            expands: true,
            minLines: null,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(
              labelText: 'Markdown result',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: 'Type here or choose a starting point.',
              border: OutlineInputBorder(),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    return Scaffold(
      appBar: AppBar(
        title: widget.edit
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Manual merge', overflow: TextOverflow.ellipsis),
                  Text(
                    f.path,
                    style: Theme.of(context).textTheme.labelSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              )
            : const Text('Compare versions'),
        actions: [
          if (widget.edit)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: text,
                builder: (context, value, _) => FilledButton(
                  onPressed: value.text.isEmpty
                      ? null
                      : () => Navigator.pop(context, text.text),
                  child: const Text('Accept draft'),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: widget.edit
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(builder: mergeEditor),
              )
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  SelectableText(
                    f.path,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  version('On this device', f.local, f.remote),
                  version('On the server', f.remote, f.local),
                  if (f.base != null)
                    version('Common ancestor', f.base, f.base),
                  if (widget.draft != null)
                    version('Merge draft', widget.draft, f.local),
                ],
              ),
      ),
    );
  }
}
