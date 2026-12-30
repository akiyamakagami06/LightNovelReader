import 'dart:convert';

class SourceAction {
  const SourceAction({
    required this.label,
    required this.url,
    this.icon = 'web',
  });

  final String label;
  final String url;
  final String icon;

  Map<String, Object?> toJson() => {
    'label': label,
    'url': url,
    if (icon.isNotEmpty) 'icon': icon,
  };

  factory SourceAction.fromJson(Map<String, dynamic> map) => SourceAction(
    label: (map['label'] as String?)?.trim() ?? '',
    url: (map['url'] as String?)?.trim() ?? '',
    icon: (map['icon'] as String?)?.trim() ?? 'web',
  );

  /// Resolves `{{bookId}}` and `{{bookUrl}}` placeholders for a specific book.
  String resolveUrl({String bookUrl = ''}) {
    var result = url;
    if (bookUrl.isNotEmpty) {
      result = result.replaceAll('{{bookUrl}}', bookUrl);
      final idMatch = RegExp(r'(\d+)(?:\.html?|$)').firstMatch(bookUrl);
      if (idMatch != null) {
        result = result.replaceAll('{{bookId}}', idMatch.group(1)!);
      }
    }
    return result;
  }
}

/// Human-readable JSON rule format for custom & built-in book sources.
/// Selector syntax supports `cssSelector` (text), `cssSelector@attrName` (attribute),
/// and `cssSelector[index]@attrName`.
class BookSourceRule {
  const BookSourceRule({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.charset = 'auto',
    this.headers = const {},
    this.loginUrl = '',
    this.shelfUrl = '',
    this.accountActions = const [],
    this.bookActions = const [],
    this.discoverFeeds = const {},
    this.discoverList = '',
    required this.searchUrl,
    this.searchMethod = 'GET',
    this.searchBody = '',
    required this.searchList,
    required this.searchTitle,
    this.searchAuthor = '',
    this.searchCover = '',
    required this.searchBookUrl,
    this.searchIntro = '',
    this.detailTitle = '',
    this.detailAuthor = '',
    this.detailCover = '',
    this.detailIntro = '',
    this.tocUrl = '',
    required this.tocList,
    this.tocVolume = '',
    required this.tocTitle,
    required this.tocChapterUrl,
    required this.contentSelector,
    this.contentImageSelector = 'img@src',
    this.contentRemoveSelectors = const [],
  });

  final String id;
  final String name;
  final String baseUrl;
  final String charset;
  final Map<String, String> headers;
  final String loginUrl;
  final String shelfUrl;
  final List<SourceAction> accountActions;
  final List<SourceAction> bookActions;
  final Map<String, String> discoverFeeds;
  final String discoverList;
  final String searchUrl;
  final String searchMethod;
  final String searchBody;
  final String searchList;
  final String searchTitle;
  final String searchAuthor;
  final String searchCover;
  final String searchBookUrl;
  final String searchIntro;
  final String detailTitle;
  final String detailAuthor;
  final String detailCover;
  final String detailIntro;
  final String tocUrl;
  final String tocList;
  final String tocVolume;
  final String tocTitle;
  final String tocChapterUrl;
  final String contentSelector;
  final String contentImageSelector;
  final List<String> contentRemoveSelectors;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'charset': charset,
    if (headers.isNotEmpty) 'headers': headers,
    if (loginUrl.isNotEmpty) 'loginUrl': loginUrl,
    if (shelfUrl.isNotEmpty) 'shelfUrl': shelfUrl,
    if (accountActions.isNotEmpty)
      'accountActions': [for (final a in accountActions) a.toJson()],
    if (bookActions.isNotEmpty)
      'bookActions': [for (final a in bookActions) a.toJson()],
    if (discoverFeeds.isNotEmpty) 'discoverFeeds': discoverFeeds,
    if (discoverList.isNotEmpty) 'discoverList': discoverList,
    'searchUrl': searchUrl,
    'searchMethod': searchMethod,
    if (searchBody.isNotEmpty) 'searchBody': searchBody,
    'searchList': searchList,
    'searchTitle': searchTitle,
    if (searchAuthor.isNotEmpty) 'searchAuthor': searchAuthor,
    if (searchCover.isNotEmpty) 'searchCover': searchCover,
    'searchBookUrl': searchBookUrl,
    if (searchIntro.isNotEmpty) 'searchIntro': searchIntro,
    if (detailTitle.isNotEmpty) 'detailTitle': detailTitle,
    if (detailAuthor.isNotEmpty) 'detailAuthor': detailAuthor,
    if (detailCover.isNotEmpty) 'detailCover': detailCover,
    if (detailIntro.isNotEmpty) 'detailIntro': detailIntro,
    if (tocUrl.isNotEmpty) 'tocUrl': tocUrl,
    'tocList': tocList,
    if (tocVolume.isNotEmpty) 'tocVolume': tocVolume,
    'tocTitle': tocTitle,
    'tocChapterUrl': tocChapterUrl,
    'contentSelector': contentSelector,
    'contentImageSelector': contentImageSelector,
    if (contentRemoveSelectors.isNotEmpty)
      'contentRemoveSelectors': contentRemoveSelectors,
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory BookSourceRule.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('书源规则必须是 JSON 对象');
    }
    return BookSourceRule.fromJson(decoded);
  }

  factory BookSourceRule.fromJson(Map<String, dynamic> map) {
    String req(String key) {
      final v = (map[key] as String?)?.trim() ?? '';
      if (v.isEmpty) throw FormatException('书源缺少必填字段：$key');
      return v;
    }

    String opt(String key, [String fallback = '']) =>
        (map[key] as String?)?.trim() ?? fallback;

    final rawHeaders = map['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        headers['${entry.key}'] = '${entry.value}';
      }
    }

    List<SourceAction> parseActions(Object? raw) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map<String, dynamic>)
            SourceAction.fromJson(item),
      ].where((a) => a.label.isNotEmpty && a.url.isNotEmpty).toList();
    }

    final rawFeeds = map['discoverFeeds'];
    final discoverFeeds = <String, String>{};
    if (rawFeeds is Map) {
      for (final entry in rawFeeds.entries) {
        final k = '${entry.key}'.trim();
        final v = '${entry.value}'.trim();
        if (k.isNotEmpty && v.isNotEmpty) discoverFeeds[k] = v;
      }
    }

    final rawRemovals = map['contentRemoveSelectors'];
    final removals = <String>[
      if (rawRemovals is List)
        for (final item in rawRemovals)
          if (item is String && item.trim().isNotEmpty) item.trim(),
    ];

    return BookSourceRule(
      id: req('id'),
      name: req('name'),
      baseUrl: req('baseUrl'),
      charset: opt('charset', 'auto'),
      headers: headers,
      loginUrl: opt('loginUrl'),
      shelfUrl: opt('shelfUrl'),
      accountActions: parseActions(map['accountActions']),
      bookActions: parseActions(map['bookActions']),
      discoverFeeds: discoverFeeds,
      discoverList: opt('discoverList'),
      searchUrl: req('searchUrl'),
      searchMethod: opt('searchMethod', 'GET').toUpperCase(),
      searchBody: opt('searchBody'),
      searchList: req('searchList'),
      searchTitle: req('searchTitle'),
      searchAuthor: opt('searchAuthor'),
      searchCover: opt('searchCover'),
      searchBookUrl: req('searchBookUrl'),
      searchIntro: opt('searchIntro'),
      detailTitle: opt('detailTitle'),
      detailAuthor: opt('detailAuthor'),
      detailCover: opt('detailCover'),
      detailIntro: opt('detailIntro'),
      tocUrl: opt('tocUrl'),
      tocList: req('tocList'),
      tocVolume: opt('tocVolume'),
      tocTitle: req('tocTitle'),
      tocChapterUrl: req('tocChapterUrl'),
      contentSelector: req('contentSelector'),
      contentImageSelector: opt('contentImageSelector', 'img@src'),
      contentRemoveSelectors: removals,
    );
  }
}
