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

typedef BrowserHtmlFallback = Future<({String url, String html})?> Function(
  Uri uri,
);

class BookSourceEngine {
  BookSourceEngine({
    required this.db,
    required this.cacheManager,
    http.Client? client,
    this.browserHtmlFallback,
  }) : _client = client ?? http.Client();

  final AppDatabase db;
  final CacheManager cacheManager;
  final http.Client _client;
  BrowserHtmlFallback? browserHtmlFallback;
  final Set<String> _preferBrowserSources = {};

  String _cookieKey(String sourceId) => 'source.cookie.$sourceId';
  String _uaKey(String sourceId) => 'source.ua.$sourceId';
  String _loggedInKey(String sourceId) => 'source.loggedIn.$sourceId';

  Future<String> getCookie(String sourceId) async =>
      (await db.getSetting(_cookieKey(sourceId))) ?? '';

  Future<String> getUserAgent(String sourceId) async =>
      (await db.getSetting(_uaKey(sourceId))) ?? '';

  Future<void> saveCookie(
    String sourceId,
    String cookie, {
    String? userAgent,
    bool markLoggedIn = true,
  }) async {
    final trimmed = cookie.trim();
    await db.setSetting(_cookieKey(sourceId), trimmed);
    if (markLoggedIn || trimmed.isNotEmpty) {
      await db.setSetting(_loggedInKey(sourceId), 'true');
    }
    if (userAgent != null && userAgent.trim().isNotEmpty) {
      await db.setSetting(_uaKey(sourceId), userAgent.trim());
    }
  }

  Future<void> clearCookie(String sourceId) async {
    await db.setSetting(_cookieKey(sourceId), '');
    await db.setSetting(_uaKey(sourceId), '');
    await db.setSetting(_loggedInKey(sourceId), '');
    _preferBrowserSources.remove(sourceId);
  }

  Future<bool> hasCookie(String sourceId) async {
    final flag = await db.getSetting(_loggedInKey(sourceId));
    if (flag == 'true') return true;
    return (await getCookie(sourceId)).isNotEmpty;
  }

  /// Logs in via standard web form (e.g. Wenku8 `login.php?do=submit`)
  /// and persists returned session cookies for subsequent discover/search/read calls.
  Future<String> loginWithPassword({
    required BookSource source,
    required String username,
    required String password,
  }) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    if (rule.loginUrl.isEmpty) {
      throw const FormatException('该书源未配置登录地址，请改用「粘贴 Cookie」方式');
    }
    final uri = Uri.parse(rule.loginUrl);
    final encodedUser = _encodeQueryKeyword(username.trim(), rule.charset);
    final encodedPass = _encodeQueryKeyword(password, rule.charset);
    final body =
        'username=$encodedUser&password=$encodedPass&usecookie=315360000&action=login&submit=%B5%C7%20%C2%BC';

    final response = await _sendRequest(
      uri,
      sourceId: source.id,
      method: 'POST',
      headers: {
        ...rule.headers,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: body,
    );

    final cookieHeader = _extractCookiesFromHeaders(response.headers);
    final htmlText = _decodeResponse(response, rule.charset);

    if (_isCloudflareBlocked(response.statusCode, htmlText)) {
      throw const FormatException(
        '网站触发了 Cloudflare 防护，无法直接提交账号密码；请先在手机浏览器打开网站登录，再点「粘贴 Cookie」。',
      );
    }
    if (cookieHeader.isEmpty) {
      if (htmlText.contains('密码错误') || htmlText.contains('用户不存在')) {
        throw const FormatException('账号或密码错误，请核对后重试');
      }
      throw const FormatException('未收到登录 Cookie，可能需要先在浏览器完成验证后粘贴 Cookie');
    }

    await saveCookie(source.id, cookieHeader);
    return cookieHeader;
  }

  /// Fetches a discover feed (e.g., 最新更新 / 总排行榜 / 月排行榜 / 完结轻小说).
  Future<List<RemoteBookSummary>> fetchDiscover(
    BookSource source,
    String feedUrlTemplate, {
    int page = 1,
  }) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final urlStr = feedUrlTemplate.replaceAll('{{page}}', '$page');
    final uri = Uri.parse(urlStr);

    final (htmlText, baseUri) = await _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      headers: rule.headers,
      charsetName: rule.charset,
    );

    final doc = html_parser.parse(htmlText);
    final listSelector = rule.discoverList.isNotEmpty
        ? rule.discoverList
        : rule.searchList;
    return _parseBookCards(doc, baseUri, source.id, rule, listSelector);
  }

  Future<List<RemoteBookSummary>> search(
    BookSource source,
    String keyword,
  ) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final encodedKey = _encodeQueryKeyword(keyword, rule.charset);
    final urlStr = rule.searchUrl.replaceAll('{{key}}', encodedKey);
    final uri = Uri.parse(urlStr);

    final (htmlText, baseUri) = await _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      method: rule.searchMethod,
      headers: rule.headers,
      body: rule.searchBody.isNotEmpty
          ? rule.searchBody.replaceAll('{{key}}', encodedKey)
          : null,
      charsetName: rule.charset,
      allowFallback: rule.searchMethod == 'GET',
    );

    final doc = html_parser.parse(htmlText);

    // Wenku8 redirects directly to `/book/xxxx.htm` when there is an exact 1-book match.
    final cards = _parseBookCards(doc, baseUri, source.id, rule, rule.searchList);
    if (cards.isEmpty && baseUri.path.contains('/book/')) {
      final directTitle = rule.detailTitle.isNotEmpty
          ? _extractFromDoc(doc, rule.detailTitle)
          : '';
      if (directTitle.isNotEmpty) {
        final rawCover = rule.detailCover.isNotEmpty
            ? _extractFromDoc(doc, rule.detailCover)
            : '';
        var directAuthor = rule.detailAuthor.isNotEmpty
            ? _extractFromDoc(doc, rule.detailAuthor)
                .replaceAll(RegExp(r'\[推一下!?\]|\[举报/报错\]'), '')
                .trim()
            : '';
        if (directAuthor == directTitle) directAuthor = '';
        return [
          RemoteBookSummary(
            sourceId: source.id,
            title: directTitle,
            bookUrl: baseUri.toString(),
            author: directAuthor,
            coverUrl: rawCover.isNotEmpty ? _resolveUrl(baseUri, rawCover) : '',
            intro: rule.detailIntro.isNotEmpty
                ? _extractFromDoc(doc, rule.detailIntro)
                : '',
          ),
        ];
      }
    }
    return cards;
  }

  List<RemoteBookSummary> _parseBookCards(
    dom.Document doc,
    Uri baseUri,
    String sourceId,
    BookSourceRule rule,
    String listSelector,
  ) {
    final results = <RemoteBookSummary>[];
    for (final node in doc.querySelectorAll(listSelector)) {
      final title = _extract(node, rule.searchTitle);
      final rawUrl = _extract(node, rule.searchBookUrl);
      if (title.isEmpty || rawUrl.isEmpty) continue;
      final rawCover = rule.searchCover.isNotEmpty
          ? _extract(node, rule.searchCover)
          : '';
      results.add(
        RemoteBookSummary(
          sourceId: sourceId,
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
    final (detailHtml, detailBase) = await _fetchHtmlResilient(
      uri: detailUri,
      sourceId: source.id,
      headers: rule.headers,
      charsetName: rule.charset,
    );
    final detailDoc = html_parser.parse(detailHtml);

    var title = rule.detailTitle.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailTitle)
        : '';
    var author = rule.detailAuthor.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailAuthor)
        : '';
    var rawCover = rule.detailCover.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailCover)
        : '';
    var intro = rule.detailIntro.isNotEmpty
        ? _extractFromDoc(detailDoc, rule.detailIntro)
        : '';

    // Wenku8 detail page cleanup: avoid grabbing "[推一下!][举报/报错]" as author
    // or "最新章节" as intro.
    if (source.id == 'wenku8_web') {
      title = title
          .replaceAll(RegExp(r'\[推一下!\]|\[举报/报错\]'), '')
          .trim();

      String? cellAuthor;
      for (final td in detailDoc.querySelectorAll('td')) {
        final t = td.text.trim();
        final m = RegExp(r'^小说作者[:：]\s*(.+)$').firstMatch(t);
        if (m != null) {
          cellAuthor = m.group(1)!.trim();
          break;
        }
      }

      final pageText = detailDoc.body?.text ?? '';
      if (cellAuthor != null && cellAuthor.isNotEmpty) {
        author = cellAuthor;
      } else {
        final authorMatch = RegExp(r'小说作者[:：]\s*([^\r\n]+)').firstMatch(pageText);
        if (authorMatch != null) {
          author = authorMatch.group(1)!
              .split(RegExp(r'文章状态|最后更新|全文长度|文库分类'))
              .first
              .trim();
        } else {
          author = author
              .replaceAll(RegExp(r'\[推一下!\]|\[举报/报错\]'), '')
              .trim();
          if (author == title || author == summary.title) author = '';
        }
      }

      final spans = detailDoc.querySelectorAll('#content span[style*="font-size:14px"]');
      if (spans.length >= 2) {
        intro = spans.last.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      } else {
        final introMatch = RegExp(
          r'内容简介[:：]\s*([\s\S]{10,1200})',
        ).firstMatch(pageText);
        if (introMatch != null) {
          intro = introMatch.group(1)!
              .split(RegExp(r'小说目录|最新章节|热门书评'))
              .first
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
        }
      }

      if (rawCover.isEmpty) {
        final aidMatch = RegExp(r'/book/(\d+)\.htm').firstMatch(summary.bookUrl);
        final aid = aidMatch != null ? int.tryParse(aidMatch.group(1)!) : null;
        if (aid != null && aid > 0) {
          rawCover =
              'https://img.wenku8.com/image/${aid ~/ 1000}/$aid/${aid}s.jpg';
        }
      }
    }

    var tocDoc = detailDoc;
    var tocBase = detailBase;
    if (rule.tocUrl.isNotEmpty) {
      final rawTocUrl = _extractFromDoc(detailDoc, rule.tocUrl);
      if (rawTocUrl.isNotEmpty) {
        final tocUri = Uri.parse(_resolveUrl(detailBase, rawTocUrl));
        final (tocHtml, resolvedTocBase) = await _fetchHtmlResilient(
          uri: tocUri,
          sourceId: source.id,
          headers: rule.headers,
          charsetName: rule.charset,
        );
        tocDoc = html_parser.parse(tocHtml);
        tocBase = resolvedTocBase;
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

  /// Public resilient HTML fetcher shared by source-specific native services
  /// (e.g. Wenku8 profile, vote, cloud shelf, and reviews).
  Future<(String, Uri)> fetchHtmlForSource(BookSource source, Uri uri) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    return _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      headers: rule.headers,
      charsetName: rule.charset,
    );
  }

  /// Public form-POST helper for native interactive features (posting reviews / replies).
  Future<String> postFormForSource(
    BookSource source,
    Uri uri,
    Map<String, String> fields,
  ) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final encodedBody = fields.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${_encodeQueryKeyword(e.value, rule.charset)}',
        )
        .join('&');
    final (html, _) = await _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      method: 'POST',
      headers: {
        ...rule.headers,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: encodedBody,
      charsetName: rule.charset,
      allowFallback: false,
    );
    return html;
  }

  /// Syncs the user's cloud bookshelf from a logged-in source (e.g. Wenku8 `bookcase.php`)
  /// into the local SQLite shelf without overwriting existing reading progress.
  Future<int> syncRemoteShelf(BookSource source) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    if (rule.shelfUrl.isEmpty) {
      throw const FormatException('当前书源未配置云书架地址');
    }
    final uri = Uri.parse(rule.shelfUrl);
    final (htmlText, baseUri) = await _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      headers: rule.headers,
      charsetName: rule.charset,
    );
    final doc = html_parser.parse(htmlText);

    final seenBookUrls = <String>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    var syncedCount = 0;

    // Wenku8 bookcase links can be:
    // - /book/<aid>.htm
    // - /modules/article/articleinfo.php?id=<aid>
    // - /modules/article/readbookcase.php?bid=<bid>&aid=<aid>
    // Skip delete/action links (delid=, delbookcase, chapter/cid=).
    final aidRegex = RegExp(
      r'(?:/book/(\d+)\.htm|articleinfo\.php\?[^"\s]*\bid=(\d+)|readbookcase\.php\?[^"\s]*\baid=(\d+)|readbookcase\.php\?[^"\s]*\bbid=(\d+))',
      caseSensitive: false,
    );

    for (final link in doc.querySelectorAll('a[href]')) {
      final rawHref = (link.attributes['href'] ?? '').trim();
      final lowerHref = rawHref.toLowerCase();
      if (lowerHref.contains('delid=') ||
          lowerHref.contains('delbookcase') ||
          lowerHref.contains('cid=')) {
        continue;
      }
      final match = aidRegex.firstMatch(rawHref);
      if (match == null) continue;
      final aidStr =
          match.group(1) ?? match.group(2) ?? match.group(3) ?? match.group(4);
      if (aidStr == null) continue;
      final aid = int.tryParse(aidStr);
      if (aid == null || aid <= 0) continue;

      final title = link.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty ||
          title == '移出书架' ||
          title == '删除' ||
          title == '阅读' ||
          title == '目录') {
        continue;
      }

      final bookUrl = baseUri.resolve('/book/$aid.htm').toString();
      if (!seenBookUrls.add(bookUrl)) continue;

      final bookHash = sha256
          .convert(utf8.encode('${source.id}:$bookUrl'))
          .toString()
          .substring(0, 16);
      final bookId = '${source.id}:$bookHash';
      final coverUrl =
          'https://img.wenku8.com/image/${aid ~/ 1000}/$aid/${aid}s.jpg';

      final existing = await db.getBook(bookId);
      if (existing == null) {
        await db.upsertBook(
          Book(
            id: bookId,
            sourceId: source.id,
            title: title,
            coverUrl: coverUrl,
            localPath: bookUrl,
            inShelf: true,
            updatedAt: now,
          ),
        );
      } else if (!existing.deleted && (!existing.inShelf || existing.coverUrl.isEmpty)) {
        await db.upsertBook(
          existing.copyWith(
            inShelf: true,
            coverUrl: existing.coverUrl.isEmpty ? coverUrl : existing.coverUrl,
            localPath: existing.localPath.isEmpty ? bookUrl : existing.localPath,
            updatedAt: now,
          ),
        );
      }
      syncedCount++;
    }
    return syncedCount;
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
    final (htmlText, baseUri) = await _fetchHtmlResilient(
      uri: uri,
      sourceId: source.id,
      headers: rule.headers,
      charsetName: rule.charset,
    );
    final doc = html_parser.parse(htmlText);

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

    final candidates = <Uri>[
      if (imageUrl.startsWith('http://'))
        Uri.parse(imageUrl.replaceFirst('http://', 'https://')),
      Uri.parse(imageUrl),
    ];

    for (final candidate in candidates) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final resp = await _sendRequest(
            candidate,
            sourceId: sourceId,
            headers: headers,
          );
          if (resp.statusCode >= 200 &&
              resp.statusCode < 300 &&
              resp.bodyBytes.isNotEmpty) {
            final bytes = resp.bodyBytes;
            await cacheManager.putBytes(cacheKey, bytes, extension: '.img');
            return bytes;
          }
          break;
        } catch (_) {
          if (attempt == 1) continue;
        }
      }
    }
    return null;
  }

  /// Resilient HTML fetcher: automatically falls back to the mounted native
  /// WebView on HTTP 403/503 OR transient SocketException/connection aborts,
  /// and remembers sources that require browser transport for this session.
  Future<(String, Uri)> _fetchHtmlResilient({
    required Uri uri,
    required String sourceId,
    String method = 'GET',
    Map<String, String> headers = const {},
    String? body,
    required String charsetName,
    bool allowFallback = true,
  }) async {
    final useBrowserDirect = allowFallback &&
        method == 'GET' &&
        browserHtmlFallback != null &&
        (_preferBrowserSources.contains(sourceId) ||
            ((await db.getSetting(_loggedInKey(sourceId))) == 'true' &&
                (await getCookie(sourceId)).isEmpty));

    if (useBrowserDirect) {
      final direct = await browserHtmlFallback!(uri);
      if (direct != null && direct.html.isNotEmpty) {
        final resolvedUri = Uri.tryParse(direct.url) ?? uri;
        _guardResponseHealth(200, direct.html);
        return (direct.html, resolvedUri);
      }
    }

    http.Response? response;
    Object? networkError;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        response = await _sendRequest(
          uri,
          sourceId: sourceId,
          method: method,
          headers: headers,
          body: body,
        );
        networkError = null;
        break;
      } catch (e) {
        networkError = e;
      }
    }

    if (response == null) {
      if (allowFallback && method == 'GET' && browserHtmlFallback != null) {
        final fallback = await browserHtmlFallback!(uri);
        if (fallback != null && fallback.html.isNotEmpty) {
          _preferBrowserSources.add(sourceId);
          final resolvedUri = Uri.tryParse(fallback.url) ?? uri;
          _guardResponseHealth(200, fallback.html);
          return (fallback.html, resolvedUri);
        }
      }
      throw networkError ?? const FormatException('网络连接中断，请稍后重试');
    }

    final htmlText = _decodeResponse(response, charsetName);
    final baseUri = response.request?.url ?? uri;
    final blocked = response.statusCode == 403 ||
        response.statusCode == 503 ||
        _isCloudflareBlocked(response.statusCode, htmlText);

    if (blocked && allowFallback && browserHtmlFallback != null) {
      final fallback = await browserHtmlFallback!(uri);
      if (fallback != null && fallback.html.isNotEmpty) {
        _preferBrowserSources.add(sourceId);
        final resolvedUri = Uri.tryParse(fallback.url) ?? uri;
        _guardResponseHealth(200, fallback.html);
        return (fallback.html, resolvedUri);
      }
    }
    _guardResponseHealth(response.statusCode, htmlText);
    return (htmlText, baseUri);
  }

  Future<http.Response> _sendRequest(
    Uri uri, {
    String? sourceId,
    String method = 'GET',
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final savedCookie = sourceId != null ? await getCookie(sourceId) : '';
    final savedUa = sourceId != null ? await getUserAgent(sourceId) : '';
    final mergedHeaders = <String, String>{
      'User-Agent': savedUa.isNotEmpty
          ? savedUa
          : 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      ...headers,
      if (savedUa.isNotEmpty) 'User-Agent': savedUa,
      if (savedCookie.isNotEmpty) 'Cookie': savedCookie,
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

  bool _isCloudflareBlocked(int statusCode, String htmlText) {
    final lower = htmlText.toLowerCase();
    return (statusCode == 403 || statusCode == 503) &&
        (lower.contains('just a moment') ||
            lower.contains('cf-browser-verification') ||
            lower.contains('cloudflare'));
  }

  void _guardResponseHealth(int statusCode, String htmlText) {
    if (_isCloudflareBlocked(statusCode, htmlText)) {
      throw const FormatException(
        '网站触发了防护验证，请点击下方「内置浏览器验证 / 登录」，在网页中通过验证后即可自动同步。',
      );
    }
    if (htmlText.contains('请先登录') ||
        htmlText.contains('您还没有登录') ||
        (htmlText.contains('login.php') && htmlText.contains('用户登录'))) {
      throw const FormatException(
        '该页面需要登录轻小说文库账号，请点击「内置浏览器验证 / 登录」登录后自动刷新。',
      );
    }
    if (statusCode >= 400) {
      throw FormatException('网站返回错误状态码（HTTP $statusCode）');
    }
  }

  String _extractCookiesFromHeaders(Map<String, String> headers) {
    final raw = headers['set-cookie'] ?? '';
    if (raw.isEmpty) return '';
    final pairs = <String>[];
    // Split combined set-cookie header safely (ignoring Expires=Mon, 01 Jan ... commas).
    final parts = raw.split(RegExp(r',(?=\s*[A-Za-z0-9_\-]+=)'));
    for (final part in parts) {
      final firstSegment = part.split(';').first.trim();
      if (firstSegment.contains('=')) {
        pairs.add(firstSegment);
      }
    }
    return pairs.join('; ');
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
    if (attr == 'src') {
      final direct = (el.attributes['src'] ?? '').trim();
      final lazy = (el.attributes['data-src'] ??
              el.attributes['data-original'] ??
              '')
          .trim();
      if (direct.isEmpty || direct.startsWith('data:image')) {
        return lazy.isNotEmpty ? lazy : direct;
      }
      return direct;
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
