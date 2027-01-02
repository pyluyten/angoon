import 'dart:collection';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'notes.dart';
import 'wiki_links.dart';

class NoteGraph {
  NoteGraph._(this.neighbors, this.centers, this.size, this.links);
  final List<Set<int>> neighbors;
  final List<Offset> centers;
  final Size size;
  final int links;

  factory NoteGraph.build(List<Note> notes) {
    final ids = {for (var i = 0; i < notes.length; i++) notes[i].filename: i};
    final neighbors = List.generate(notes.length, (_) => <int>{});
    final resolved = <String, int?>{};
    var links = 0;
    for (var i = 0; i < notes.length; i++) {
      for (final target in notes[i].wikiTargets) {
        final j = resolved.putIfAbsent(target, () {
          try {
            return ids[resolveWikiLink(notes, target)?.filename];
          } on FormatException {
            return null;
          }
        });
        if (j != null && i != j && neighbors[i].add(j)) {
          neighbors[j].add(i);
          links++;
        }
      }
    }

    // Visit connected groups together, starting with the largest hubs.
    final order = List.generate(notes.length, (i) => i)
      ..sort((a, b) {
        final degree = neighbors[b].length.compareTo(neighbors[a].length);
        return degree != 0
            ? degree
            : notes[a].filename.compareTo(notes[b].filename);
      });
    // Place each neighbor in the nearest free slot on a golden-angle spiral.
    // Isolated notes occupy the remaining outer slots.
    final slots = List.generate(notes.length, (index) {
      final angle = index * math.pi * (3 - math.sqrt(5));
      final radius = math.sqrt(index) * 90;
      return Offset(1.45 * radius * math.cos(angle), radius * math.sin(angle));
    });
    final visited = <int>{};
    final queue = Queue<(int, Offset?)>();
    final points = List.filled(notes.length, Offset.zero);
    var bounds = Rect.zero;
    for (final root in order) {
      if (!visited.add(root)) continue;
      queue.add((root, null));
      while (queue.isNotEmpty) {
        final (i, parent) = queue.removeFirst();
        var slot = 0;
        if (parent != null) {
          var best = double.infinity;
          for (var k = 0; k < slots.length; k++) {
            final distance = (slots[k] - parent).distanceSquared;
            if (distance < best) {
              best = distance;
              slot = k;
            }
          }
        }
        final point = slots.removeAt(slot);
        points[i] = point;
        bounds = bounds.expandToInclude(
          Rect.fromCenter(center: point, width: 144, height: 110),
        );
        for (final j in neighbors[i]) {
          if (visited.add(j)) queue.add((j, point));
        }
      }
    }
    return NoteGraph._(
      neighbors,
      [for (final p in points) p - bounds.topLeft],
      bounds.size,
      links,
    );
  }
}

Future<NoteGraph> _build(List<Note> notes) async {
  if (notes.length < 80) return NoteGraph.build(notes);
  return Isolate.run(() => NoteGraph.build(notes));
}

Future<Note?> openGraph(BuildContext context, List<Note> notes) {
  FocusScope.of(context).unfocus();
  return Navigator.push<Note>(
    context,
    MaterialPageRoute(builder: (_) => GraphPage(notes)),
  );
}

class GraphPage extends StatefulWidget {
  const GraphPage(this.notes, {super.key});
  final List<Note> notes;

  @override
  State<GraphPage> createState() => _GraphPageState();
}

class _GraphPageState extends State<GraphPage> {
  late final graph = _build(widget.notes);
  final view = TransformationController();
  int? hover;
  Size? viewport;
  double fit = 1;
  bool overview = false;

  void updateDetail() {
    final compact = view.value.getMaxScaleOnAxis() < .5;
    if (compact != overview) setState(() => overview = compact);
  }

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }

  void zoom(Size area, double factor) {
    final center = area.center(Offset.zero);
    final anchor = view.toScene(center);
    final scale = (view.value.getMaxScaleOnAxis() * factor).clamp(fit, 4.0);
    view.value = Matrix4.identity()
      ..translateByDouble(
        center.dx - anchor.dx * scale,
        center.dy - anchor.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
    updateDetail();
  }

  Widget canvas(NoteGraph data, Size area) {
    final colors = Theme.of(context).colorScheme;
    fit = math.min(
      1.0,
      math.min(area.width / data.size.width, area.height / data.size.height),
    );
    final offset =
        area.center(Offset.zero) - data.size.center(Offset.zero) * fit;
    void reset() {
      view.value = Matrix4.identity()
        ..translateByDouble(offset.dx, offset.dy, 0, 1)
        ..scaleByDouble(fit, fit, fit, 1);
    }

    if (viewport != area) {
      viewport = area;
      overview = fit < .5;
      reset();
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        InteractiveViewer(
          transformationController: view,
          onInteractionUpdate: (_) => updateDetail(),
          constrained: false,
          boundaryMargin: const EdgeInsets.all(double.infinity),
          minScale: fit,
          maxScale: 4,
          child: SizedBox.fromSize(
            size: data.size,
            child: CustomPaint(
              painter: _Edges(data, colors, hover),
              child: Stack(
                children: [
                  for (var i = 0; i < widget.notes.length; i++)
                    node(i, data, colors),
                ],
              ),
            ),
          ),
        ),
        if (hover case final i?)
          Positioned(
            left: 12,
            bottom: 12,
            right: 168,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Material(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Text(
                      widget.notes[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          right: 12,
          bottom: 12,
          child: Material(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Zoom out',
                  onPressed: () => zoom(area, 1 / 1.5),
                  icon: const Icon(Icons.remove),
                ),
                IconButton(
                  tooltip: 'Fit graph',
                  onPressed: () {
                    reset();
                    updateDetail();
                  },
                  icon: const Icon(Icons.center_focus_strong),
                ),
                IconButton(
                  tooltip: 'Zoom in',
                  onPressed: () => zoom(area, 1.5),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget node(int i, NoteGraph data, ColorScheme colors) {
    final note = widget.notes[i];
    final center = data.centers[i];
    final degree = data.neighbors[i].length;
    final active = hover == i;
    final dim = hover != null && !active && !data.neighbors[i].contains(hover);
    final diameter = (12.0 + math.min(14, degree * 2)) * (overview ? 2 : 1);
    return Positioned(
      left: center.dx - 58,
      top: center.dy - 26,
      width: 116,
      height: 72,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => hover = i),
        onExit: (_) {
          if (hover == i) setState(() => hover = null);
        },
        child: Tooltip(
          message: '${note.title}\n${note.filename}',
          child: GestureDetector(
            key: ValueKey(note.filename),
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context, note),
            child: Column(
              children: [
                SizedBox(
                  height: 52,
                  child: Center(
                    child: Container(
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dim
                            ? colors.outlineVariant
                            : degree == 0
                            ? colors.outline
                            : colors.primary,
                        boxShadow: active
                            ? [
                                BoxShadow(
                                  color: colors.primary.withValues(alpha: .18),
                                  spreadRadius: 7,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
                if (!overview)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: 116,
                        child: Text(
                          note.title,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1,
                            color: dim ? colors.outline : colors.onSurface,
                            backgroundColor: colors.surface,
                            fontWeight: active
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<NoteGraph>(
    future: graph,
    builder: (context, snapshot) {
      final data = snapshot.data;
      return Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Graph view'),
              if (data != null)
                Text(
                  '${widget.notes.length} ${widget.notes.length == 1 ? "note" : "notes"} · ${data.links} ${data.links == 1 ? "link" : "links"}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
            ],
          ),
        ),
        body: SafeArea(
          child: snapshot.hasError
              ? const Center(child: Text('Could not load graph.'))
              : data == null
              ? const Center(child: CircularProgressIndicator())
              : widget.notes.isEmpty
              ? const Center(child: Text('No notes in this notebook.'))
              : LayoutBuilder(
                  builder: (_, constraints) =>
                      canvas(data, constraints.biggest),
                ),
        ),
      );
    },
  );
}

class _Edges extends CustomPainter {
  _Edges(this.graph, this.colors, this.hover);
  final NoteGraph graph;
  final ColorScheme colors;
  final int? hover;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = colors.outlineVariant;
    final highlight = Paint()
      ..color = colors.primary
      ..strokeWidth = 2;
    for (var i = 0; i < graph.centers.length; i++) {
      for (final j in graph.neighbors[i]) {
        if (j <= i) continue;
        canvas.drawLine(
          graph.centers[i],
          graph.centers[j],
          i == hover || j == hover ? highlight : line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Edges old) =>
      old.graph != graph || old.hover != hover || old.colors != colors;
}
