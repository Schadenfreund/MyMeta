/// The few lines of a GitHub release worth showing inside the app.
///
/// Reads the bullet points of the release text. "**Headline.** Details" gives
/// "Headline"; a plain bullet gives its first sentence. Long release notes are
/// cut to [max] lines spread over all sections; the rest is one click away on
/// GitHub.
class ReleaseHighlights {
  ReleaseHighlights._();

  static const int max = 6;

  /// Sections that matter on GitHub but not when deciding to update.
  static final RegExp _skipped =
      RegExp(r'known issue|thank|under the hood|download', caseSensitive: false);
  static final RegExp _bullet = RegExp(r'^[-*+]\s+(.*)$');
  static final RegExp _heading = RegExp(r'^#{1,6}\s+(.*)$');
  static final RegExp _headline = RegExp(r'^\*\*(.+?)\*\*');

  static List<String> parse(String markdown) {
    final sections = <List<({String text, bool strong, int order})>>[[]];
    var skip = false;
    var order = 0;
    for (final raw in markdown.split(RegExp(r'\r?\n'))) {
      // Indented lines are details of the bullet above.
      final heading = _heading.firstMatch(raw);
      if (heading != null) {
        skip = _skipped.hasMatch(heading.group(1)!);
        sections.add([]);
        continue;
      }
      final bullet = _bullet.firstMatch(raw)?.group(1)?.trim();
      if (skip || bullet == null) continue;
      final headline = _headline.firstMatch(bullet)?.group(1);
      final text = _plain(headline ?? _firstSentence(bullet));
      if (text.isEmpty) continue;
      sections.last.add((text: text, strong: headline != null, order: order++));
    }

    // Headlines first, one per section in turn, so no topic crowds out others.
    final picked = <({String text, bool strong, int order})>[];
    for (final strong in [true, false]) {
      final queues = [
        for (final s in sections) s.where((i) => i.strong == strong).toList(),
      ];
      while (picked.length < max && queues.any((q) => q.isNotEmpty)) {
        for (final q in queues) {
          if (q.isNotEmpty && picked.length < max) picked.add(q.removeAt(0));
        }
      }
    }
    picked.sort((a, b) => a.order.compareTo(b.order));
    return [for (final i in picked) i.text];
  }

  static String _firstSentence(String s) =>
      RegExp(r'^.*?[.!?](?=\s+[A-Z*])').firstMatch(s)?.group(0) ?? s;

  static String _plain(String s) => s
      .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'\s*\((?:#\d+(?:,\s*|\s+and\s+)?)+\)'), '')
      .replaceAll(RegExp(r'\*\*|__|`|(?<!\w)[*_]|[*_](?!\w)'), '')
      .trim()
      .replaceFirst(RegExp(r'[.:,;]+$'), '');
}
