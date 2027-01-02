import 'package:markdown/markdown.dart' as md;

// Reserve a single dash for a list item while typing in the editor.
final editorHeadingUnderline = RegExp(r'^ {0,3}(=+|-{2,})\s*$');

class WikiSyntax extends md.InlineSyntax {
  WikiSyntax() : super(r'\[\[([^\[\]\r\n]+)\]\]', startCharacter: 0x5b);

  static String hrefFor(String name) => 'wiki:${Uri.encodeComponent(name)}';

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final name = match[1]!.trim();
    if (name.isEmpty) {
      parser.addNode(md.Text(match[0]!));
    } else {
      parser.addNode(
        md.Element.text('a', name)..attributes['href'] = hrefFor(name),
      );
    }
    return true;
  }
}

// A space separates Markdown heading markers from their text. A tag has
// no space after # and must start a word, not a URL fragment or another #.
const tagWord =
    r'''#[\p{L}\p{N}_][\p{L}\p{M}\p{N}_]*(?:-[\p{L}\p{N}_][\p{L}\p{M}\p{N}_]*)*''';
const tagPattern = r'''(?<![^\s(\[{"'«“,:;])''' + tagWord;
final tagToken = RegExp(tagPattern, unicode: true);

class TagSyntax extends md.InlineSyntax {
  TagSyntax() : super('#', startCharacter: 35);

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    // InlineSyntax compiles its own pattern without Unicode support.
    final tag = tagToken.matchAsPrefix(parser.source, match.start)?[0];
    if (tag == null) {
      parser.addNode(md.Text('#'));
      return true;
    }
    parser.addNode(md.Element.text('hashtag', tag));
    parser.consume(tag.length);
    return false;
  }
}

List<md.InlineSyntax> noteSyntaxes() => [WikiSyntax(), TagSyntax()];

({Set<String> tags, Set<String> wikiTargets}) extractReferences(String source) {
  final tags = <String>{};
  final targets = <String>{};
  void collect(md.Node node) {
    if (node is! md.Element) return;
    if (node.tag == 'hashtag') {
      tags.add(node.textContent.toLowerCase());
    } else if (node.tag == 'a') {
      final label = node.textContent;
      if (node.attributes['href'] == WikiSyntax.hrefFor(label)) {
        targets.add(label);
      }
    } else if (node.tag != 'img') {
      node.children?.forEach(collect);
    }
  }

  final document = md.Document(
    inlineSyntaxes: noteSyntaxes(),
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );
  document.parse(source).forEach(collect);
  return (
    tags: Set<String>.unmodifiable(tags),
    wikiTargets: Set<String>.unmodifiable(targets),
  );
}
