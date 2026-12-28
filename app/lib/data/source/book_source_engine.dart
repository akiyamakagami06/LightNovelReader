import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:crypto/crypto.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../cache/cache_manager.dart';
import '../db/app_database.dart';
import '../models.dart';
import 'book_source_rule.dart';

class RemoteBookSummary {
  const RemoteBookSummary({
    required this.sourceId,
    required this.title,
    required this.bookUrl,
    this.author = '',
    this.coverUrl = '',
    this.intro = '',
  });

  final String sourceId;
  final String title;
  final String bookUrl;
  final String author;
  final String coverUrl;
  final String intro;
}

class RemoteBookDetail {
  const RemoteBookDetail({required this.book, required this.chapters});

  final Book book;
  final List<Chapter> chapters;
}

class BookSourceEngine {
  BookSourceEngine({
    required this.db,
    required this.cacheManager,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final AppDatabase db;
  final CacheManager cacheManager;
  final http.Client _client;

  Future<List<RemoteBookSummary>> search(
    BookSource source,
    String keyword,
  ) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final encodedKey = _encodeQueryKeyword(keyword, rule.charset);
    final urlStr = rule.searchUrl.replaceAll('{{key}}', encodedKey);
    final uri = Uri.parse(urlStr);

    final response = await _sendRequest(
      uri,
      method: rule.searchMethod,
      headers: rule.headers,
      body: rule.searchBody.isNotEmpty
          ? rule.searchBody.replaceAll('{{key}}', encodedKey)
          : null,
    );
    final htmlText = _decodeResponse(response, rule.charset);
    final doc = html_parser.parse(htmlText);
    final baseUri = response.request?.url ?? uri;

    final results = <RemoteBookSummary>[];
    for (final node in doc.querySelectorAll(rule.searchList)) {
      final title = _extract(node, rule.searchTitle);
      final rawUrl = _extract(node, rule.searchBookUrl);
      if (title.isEmpty || rawUrl.isEmpty) continue;
      final rawCover = rule.searchCover.isNotEmpty
          ? _extract(node, rule.searchCover)
          : '';
      results.add(
        RemoteBookSummary(
          sourceId: source.id,
          title: title,
          bookUrl: _resolveUrl(baseUri, rawUrl),
          author: rule.searchAuthor.isNotEmpty
              ? _extract(node, rule.searchAuthor)
              : '',
          coverUrl: rawCover.isNotEmpty ? _resolveUrl(baseUri, rawCover) : '',
          intro: rule.searchIntro.isNotEmpty
              ? _extract(node, rule.searchIntro)
              : '',
        ),
      );
    }
    return results;
  }

  Future<RemoteBookDetail> fetchDetailAndToc(
    BookSource source,
    RemoteBookSummary summary,
  ) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final detailUri = Uri.parse(summary.bookUrl);
    final detailResp = await _sendRequest(detailUri, headers: rule.headers);
    final detailHtml = _decodeResponse(detailResp, rule.charset);
    final detailDoc = html_parser.parse(detailHtml);
    final detailBase = detailResp.request?.url ?? detailUri;

    final title = rule.detailTitle.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailTitle)
        : '';
    final author = rule.detailAuthor.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailAuthor)
        : '';
    final rawCover = rule.detailCover.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailCover)
        : '';
    final intro = rule.detailIntro.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailIntro)
        : '';

    var tocDoc = detailDoc;
    var tocBase = detailBase;
    if (rule.tocUrl.isNotEmpty) {
      final rawTocUrl = _extractFromDoc(detailDoc, rule.tocUrl);
      if (rawTocUrl.isNotEmpty) {
        final tocUri = Uri.parse(_resolveUrl(detailBase, rawTocUrl));
        final tocResp = await _sendRequest(tocUri, headers: rule.headers);
        tocDoc = html_parser.parse(_decodeResponse(tocResp, rule.charset));
        tocBase = tocResp.request?.url ?? tocUri;
      }
    }

    final bookHash = sha256
        .convert(utf8.encode('${source.id}:${summary.bookUrl}'))
        .toString()
        .substring(0, 16);
    final bookId = '${source.id}:$bookHash';
    final now = DateTime.now().millisecondsSinceEpoch;

    final chapters = <Chapter>[];
    var currentVolume = '正文';
    var index = 0;

    for (final node in tocDoc.querySelectorAll(rule.tocList)) {
      if (rule.tocVolume.isNotEmpty) {
        final vol = _extractVolumeIfMatched(node, rule.tocVolume);
        if (vol.isNotEmpty) {
          currentVolume = vol;
          continue;
        }
      }
      final chTitle = _extract(node, rule.tocTitle);
      final rawChUrl = _extract(node, rule.tocChapterUrl);
      if (chTitle.isEmpty || rawChUrl.isEmpty) continue;
      chapters.add(
        Chapter(
          id: '$bookId:$index',
          bookId: bookId,
          volumeName: currentVolume,
          chapterIndex: index,
          title: chTitle,
          url: _resolveUrl(tocBase, rawChUrl),
        ),
      );
      index++;
    }

    final book = Book(
      id: bookId,
      sourceId: source.id,
      title: title.isNotEmpty ? title : summary.title,
      author: author.isNotEmpty ? author : summary.author,
      coverUrl: rawCover.isNotEmpty
          ? _resolveUrl(detailBase, rawCover)
          : summary.coverUrl,
      intro: intro.isNotEmpty ? intro : summary.intro,
      localPath: summary.bookUrl,
      inShelf: true,
      updatedAt: now,
    );

    return RemoteBookDetail(book: book, chapters: chapters);
  }

  /// Fetches chapter text, checking Caches first and storing new downloads
  /// into CacheManager under the user's LRU storage limit.
  Future<String> fetchChapterContent(
    Book book,
    Chapter chapter,
  ) async {
    final cacheKey = 'chapter:${chapter.id}:${chapter.url}';
    final cached = await cacheManager.getBytes(cacheKey, extension: '.txt');
    if (cached != null) {
      return utf8.decode(cached, allowMalformed: true);
    }

    if (chapter.url.isEmpty) {
      return '该章节没有可用的在线链接。';
    }

    final sources = await db.getBookSources();
    final source = sources.where((s) => s.id == book.sourceId).firstOrNull;
    if (source == null) {
      throw FormatException('找不到该书对应的书源：${book.sourceId}');
    }
    final rule = BookSourceRule.fromJsonString(source.ruleJson);

    final uri = Uri.parse(chapter.url);
    final resp = await _sendRequest(uri, headers: rule.headers);
    final htmlText = _decodeResponse(resp, rule.charset);
    final doc = html_parser.parse(htmlText);
    final baseUri = resp.request?.url ?? uri;

    for (final removeSel in rule.contentRemoveSelectors) {
      for (final el in doc.querySelectorAll(removeSel)) {
        el.remove();
      }
    }

    final container = doc.querySelector(rule.contentSelector) ?? doc.body;
    final parsedText = _extractChapterBody(container, baseUri);

    final encoded = Uint8List.fromList(utf8.encode(parsedText));
    final file = await cacheManager.putBytes(
      cacheKey,
      encoded,
      extension: '.txt',
    );
    await db.updateChapterCache(
      chapterId: chapter.id,
      cachedPath: file.path,
      cachedBytes: encoded.length,
      lastReadAt: DateTime.now().millisecondsSinceEpoch,
    );
    return parsedText;
  }

  Future<Uint8List?> fetchIllustrationBytes(
    String imageUrl, {
    String? sourceId,
  }) async {
    final cacheKey = 'image:$imageUrl';
    final cached = await cacheManager.getBytes(cacheKey, extension: '.img');
    if (cached != null) return cached;

    var headers = const <String, String>{};
    if (sourceId != null) {
      final sources = await db.getBookSources();
      final source = sources.where((s) => s.id == sourceId).firstOrNull;
      if (source != null) {
        headers = BookSourceRule.fromJsonString(source.ruleJson).headers;
      }
    }

    final resp = await _sendRequest(Uri.parse(imageUrl), headers: headers);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final bytes = resp.bodyBytes;
      await cacheManager.putBytes(cacheKey, bytes, extension: '.img');
      return bytes;
    }
    return null;
  }

  Future<http.Response> _sendRequest(
    Uri uri, {
    String method = 'GET',
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final mergedHeaders = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0.0.0 Mobile Safari/537.36',
      ...headers,
    };
    if (method == 'POST') {
      return _client
          .post(uri, headers: mergedHeaders, body: body)
          .timeout(const Duration(seconds: 20));
    }
    return _client
        .get(uri, headers: mergedHeaders)
        .timeout(const Duration(seconds: 20));
  }

  String _encodeQueryKeyword(String keyword, String charsetName) {
    if (charsetName.toLowerCase() == 'gbk' ||
        charsetName.toLowerCase() == 'gb2312' ||
        charsetName.toLowerCase() == 'gb18030') {
      final bytes = gbk.encode(keyword);
      return bytes
          .map((b) => '%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}')
          .join();
    }
    return Uri.encodeQueryComponent(keyword);
  }

  String _decodeResponse(http.Response response, String charsetName) {
    final lower = charsetName.toLowerCase();
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    final useGbk = lower == 'gbk' ||
        lower == 'gb2312' ||
        lower == 'gb18030' ||
        (lower == 'auto' &&
            (contentType.contains('gbk') || contentType.contains('gb2312')));
    if (useGbk) {
      return gbk.decode(response.bodyBytes, allowMalformed: true);
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  String _resolveUrl(Uri base, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return base.resolve(trimmed).toString();
  }

  String _extractFromDoc(dom.Document doc, String expr) {
    final root = doc.documentElement;
    if (root == null) return '';
    return _extract(root, expr);
  }

  String _extractVolumeIfMatched(dom.Element node, String expr) {
    final (selector, attr) = _splitExpr(expr);
    if (selector.isEmpty) return '';
    // Check if the node itself matches a simple class selector like `td.vcss`
    if (selector.contains('.')) {
      final parts = selector.split('.');
      final tagPart = parts.first.toLowerCase();
      final classPart = parts.last;
      final tagMatches = tagPart.isEmpty || node.localName?.toLowerCase() == tagPart;
      if (tagMatches && node.classes.contains(classPart)) {
        return _readAttrOrText(node, attr);
      }
    }
    final target = node.querySelector(selector);
    return target == null ? '' : _readAttrOrText(target, attr);
  }

  String _extract(dom.Element root, String expr) {
    final (selector, attr) = _splitExpr(expr);
    if (selector.isEmpty) return _readAttrOrText(root, attr);
    final idxMatch = RegExp(r'^(.+)\[(\d+)\]$').firstMatch(selector);
    if (idxMatch != null) {
      final baseSel = idxMatch.group(1)!.trim();
      final index = int.parse(idxMatch.group(2)!);
      final matches = root.querySelectorAll(baseSel);
      if (index < 0 || index >= matches.length) return '';
      return _readAttrOrText(matches[index], attr);
    }
    final target = root.querySelector(selector);
    if (target == null) return '';
    return _readAttrOrText(target, attr);
  }

  (String, String) _splitExpr(String expr) {
    final atIdx = expr.lastIndexOf('@');
    if (atIdx == -1) return (expr.trim(), 'text');
    return (expr.substring(0, atIdx).trim(), expr.substring(atIdx + 1).trim());
  }

  String _readAttrOrText(dom.Element el, String attr) {
    if (attr.isEmpty || attr == 'text') {
      return el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    return (el.attributes[attr] ?? '').trim();
  }

  String _extractChapterBody(dom.Element? container, Uri baseUri) {
    if (container == null) return '';
    final lines = <String>[];

    void walk(dom.Node node) {
      if (node is dom.Element) {
        final tag = node.localName?.toLowerCase() ?? '';
        if (tag == 'script' || tag == 'style') return;
        if (tag == 'br') {
          return;
        }
        if (tag == 'img') {
          final src = node.attributes['src'] ?? node.attributes['data-src'] ?? '';
          if (src.trim().isNotEmpty) {
            lines.add('[IMG:${_resolveUrl(baseUri, src)}]');
          }
          return;
        }
        if (const {'p', 'div', 'h1', 'h2', 'h3', 'blockquote'}.contains(tag)) {
          if (node.querySelector('img, p, div, br') != null) {
            for (final child in node.nodes) {
              walk(child);
            }
          } else {
            final text = node.text.trim();
            if (text.isNotEmpty) lines.add(text);
          }
          return;
        }
        for (final child in node.nodes) {
          walk(child);
        }
      } else if (node is dom.Text) {
        for (final part in node.text.split(RegExp(r'[\r\n]+'))) {
          final trimmed = part.trim();
          if (trimmed.isNotEmpty) lines.add(trimmed);
        }
      }
    }

    for (final child in container.nodes) {
      walk(child);
    }
    return lines.join('\n\n').trim();
  }
}
