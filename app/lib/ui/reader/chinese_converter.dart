import 'package:flutter/services.dart';

enum ChineseConvertMode {
  none(id: 'none', label: '关闭（原文）'),
  toSimplified(id: 't2s', label: '转为简体'),
  toTraditional(id: 's2t', label: '转为繁体');

  const ChineseConvertMode({required this.id, required this.label});

  final String id;
  final String label;

  static ChineseConvertMode fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => none);
}

/// Pure-Dart Simplified <-> Traditional Chinese converter backed by OpenCC
/// `TSCharacters.txt` and `STCharacters.txt` (Apache-2.0).
class ChineseConverter {
  ChineseConverter._();

  static Map<int, String>? _t2s;
  static Map<int, String>? _s2t;

  static bool get isLoaded => _t2s != null && _s2t != null;

  static Future<void> ensureLoaded() async {
    if (isLoaded) return;
    try {
      final tsRaw = await rootBundle.loadString('assets/dict/TSCharacters.txt');
      final stRaw = await rootBundle.loadString('assets/dict/STCharacters.txt');
      loadFromStrings(tsRaw, stRaw);
    } catch (_) {
      _t2s ??= const {};
      _s2t ??= const {};
    }
  }

  /// Parses OpenCC tab-separated character mapping dictionaries (`key\tval1 val2`).
  static void loadFromStrings(String tsRaw, String stRaw) {
    _t2s = _parseTable(tsRaw);
    _s2t = _parseTable(stRaw);
  }

  static Map<int, String> _parseTable(String raw) {
    final map = <int, String>{};
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final tab = trimmed.indexOf('\t');
      if (tab <= 0 || tab + 1 >= trimmed.length) continue;
      final src = trimmed.substring(0, tab);
      final targets = trimmed.substring(tab + 1).split(' ');
      if (src.runes.length == 1 && targets.isNotEmpty && targets.first.isNotEmpty) {
        map[src.runes.first] = targets.first;
      }
    }
    return map;
  }

  /// Converts [text] according to [mode]. Preserves `[IMG:...]` tokens verbatim.
  static String convert(String text, ChineseConvertMode mode) {
    if (mode == ChineseConvertMode.none || text.isEmpty) return text;
    if (text.startsWith('[IMG:') && text.endsWith(']')) return text;
    final table = mode == ChineseConvertMode.toSimplified ? _t2s : _s2t;
    if (table == null || table.isEmpty) return text;

    final buf = StringBuffer();
    for (final rune in text.runes) {
      final mapped = table[rune];
      if (mapped != null) {
        buf.write(mapped);
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf.toString();
  }
}
