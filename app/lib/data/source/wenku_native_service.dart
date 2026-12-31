import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import 'book_source_engine.dart';

class WenkuProfile {
  const WenkuProfile({
    required this.uid,
    required this.username,
    this.rank = '',
    this.score = '',
    this.experience = '',
    this.maxShelf = '',
    this.dailyVotes = '',
  });

  final String uid;
  final String username;
  final String rank;
  final String score;
  final String experience;
  final String maxShelf;
  final String dailyVotes;
}

class WenkuReviewItem {
  const WenkuReviewItem({
    required this.title,
    required this.author,
    required this.replies,
    required this.time,
    required this.url,
  });

  final String title;
  final String author;
  final String replies;
  final String time;
  final String url;
}

class WenkuReviewPost {
  const WenkuReviewPost({
    required this.author,
    required this.content,
    this.time = '',
    this.floor = 1,
  });

  final String author;
  final String content;
  final String time;
  final int floor;
}

/// Native in-app service for Wenku8 (account profile, vote, cloud favorite, reviews & replies)
/// reusing [BookSourceEngine]'s resilient Cookie + WebView transport.
class WenkuNativeService {
  const WenkuNativeService(this.engine);

  final BookSourceEngine engine;

  static int? extractAid(String bookUrl) {
    final m = RegExp(
      r'(?:/book/(\d+)\.htm|id=(\d+)|aid=(\d+))',
      caseSensitive: false,
    ).firstMatch(bookUrl);
    if (m == null) return null;
    return int.tryParse(m.group(1) ?? m.group(2) ?? m.group(3) ?? '');
  }

  Future<WenkuProfile> fetchProfile(BookSource source) async {
    final uri = Uri.parse(
      '${source.baseUrl.replaceAll(RegExp(r'/+$'), '')}/userdetail.php',
    );
    final (html, _) = await engine.fetchHtmlForSource(source, uri);
    final doc = html_parser.parse(html);

    String uid = '';
    String username = '';
    String rank = '';
    String score = '';
    String experience = '';
    String maxShelf = '';
    String dailyVotes = '';

    for (final row in doc.querySelectorAll('tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 2) continue;
      final key = cells[0].text.replaceAll(RegExp(r'\s+'), '').trim();
      final val = cells[1].text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (val.isEmpty) continue;
      if (key.contains('用户ID') || key == 'ID：' || key == 'ID:') {
        uid = val;
      } else if (key.contains('用户名') || key.contains('账号')) {
        username = val;
      } else if (key.contains('头衔') || (key.contains('等级') && rank.isEmpty)) {
        rank = val;
      } else if (key.contains('现有积分') || key.contains('积分')) {
        score = val;
      } else if (key.contains('经验')) {
        experience = val;
      } else if (key.contains('书架最大收藏量')) {
        maxShelf = val;
      } else if (key.contains('每天允许推荐次数')) {
        dailyVotes = val;
      }
    }

    if (username.isEmpty && uid.isEmpty) {
      throw const FormatException('未能解析到账号资料，请确认已完成网页登录');
    }

    return WenkuProfile(
      uid: uid,
      username: username.isNotEmpty ? username : 'UID $uid',
      rank: rank,
      score: score,
      experience: experience,
      maxShelf: maxShelf,
      dailyVotes: dailyVotes,
    );
  }

  Future<String> voteBook(BookSource source, int aid) async {
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/modules/article/uservote.php?id=$aid');
    final (html, _) = await engine.fetchHtmlForSource(source, uri);
    return _extractNoticeMessage(html, fallback: '已提交推荐请求');
  }

  Future<String> addToCloudShelf(BookSource source, int aid) async {
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/modules/article/addbookcase.php?bid=$aid');
    final (html, _) = await engine.fetchHtmlForSource(source, uri);
    return _extractNoticeMessage(html, fallback: '已提交云端收藏请求');
  }

  /// Removes a book from Wenku8 cloud bookcase by locating its `delid=` link
  /// on the user's bookcase page and submitting the removal request.
  Future<String> removeFromCloudShelf(BookSource source, int aid) async {
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final shelfUri = Uri.parse('$base/bookcase.php');
    final (html, baseUri) = await engine.fetchHtmlForSource(source, shelfUri);
    final doc = html_parser.parse(html);

    final bookMatch = RegExp(
      '(?:/book/$aid\\.htm|\\b(?:aid|bid|id)=$aid(?:&|\$))',
      caseSensitive: false,
    );

    Uri? deleteUri;
    for (final row in doc.querySelectorAll('tr')) {
      final links = row.querySelectorAll('a[href]');
      final hasTargetBook = links.any(
        (a) => bookMatch.hasMatch((a.attributes['href'] ?? '').trim()),
      );
      if (!hasTargetBook) continue;
      for (final a in links) {
        final href = (a.attributes['href'] ?? '').trim();
        final lower = href.toLowerCase();
        if (lower.contains('delid=') || lower.contains('delbookcase')) {
          deleteUri = baseUri.resolve(href);
          break;
        }
      }
      if (deleteUri != null) break;
    }

    if (deleteUri == null) {
      return '文库云端书架中未找到该书（可能已移出）';
    }
    final (delHtml, _) = await engine.fetchHtmlForSource(source, deleteUri);
    return _extractNoticeMessage(delHtml, fallback: '已从文库云端书架移出');
  }

  /// Native daily active check-in: refreshes Wenku8 user page and reports
  /// current score/experience/daily votes without jumping to a web page.
  Future<({WenkuProfile profile, String message})> dailyCheckIn(
    BookSource source,
  ) async {
    final profile = await fetchProfile(source);
    final detail = [
      if (profile.score.isNotEmpty) '${profile.score} 积分',
      if (profile.experience.isNotEmpty) '${profile.experience} 经验',
      if (profile.dailyVotes.isNotEmpty) '每日推荐 ${profile.dailyVotes} 次',
    ].join(' · ');
    return (
      profile: profile,
      message: detail.isNotEmpty ? '今日打卡完成！当前 $detail' : '今日活跃打卡完成',
    );
  }

  /// Native review posting (stays inside App, no webview jump).
  Future<String> postReview({
    required BookSource source,
    required int aid,
    required String title,
    required String content,
  }) async {
    final cleanTitle = title.trim();
    final cleanContent = content.trim();
    if (cleanTitle.isEmpty || cleanContent.isEmpty) {
      throw const FormatException('书评标题和正文不能为空');
    }
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/modules/article/reviews.php?aid=$aid');
    final html = await engine.postFormForSource(source, uri, {
      'ptitle': cleanTitle,
      'pcontent': cleanContent,
      'action': 'newpost',
      'Submit': '发表书评',
    });
    return _extractNoticeMessage(html, fallback: '书评已提交');
  }

  /// Native reply to an existing review thread (stays inside App, no webview jump).
  Future<String> postReviewReply({
    required BookSource source,
    required String threadUrl,
    required String content,
  }) async {
    final cleanContent = content.trim();
    if (cleanContent.isEmpty) {
      throw const FormatException('回复内容不能为空');
    }
    final html = await engine.postFormForSource(
      source,
      Uri.parse(threadUrl),
      {
        'pcontent': cleanContent,
        'action': 'newpost',
        'Submit': '发表回复',
      },
    );
    return _extractNoticeMessage(html, fallback: '回复已提交');
  }

  Future<List<WenkuReviewItem>> fetchReviews(
    BookSource source,
    int aid, {
    int page = 1,
  }) async {
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(
      '$base/modules/article/reviews.php?aid=$aid&page=$page',
    );
    final (html, baseUri) = await engine.fetchHtmlForSource(source, uri);
    final doc = html_parser.parse(html);

    final items = <WenkuReviewItem>[];
    for (final row in doc.querySelectorAll('table tr')) {
      final link = row.querySelector('a[href*="reviewshow.php"]');
      if (link == null) continue;
      final title = link.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final href = (link.attributes['href'] ?? '').trim();
      if (title.isEmpty || href.isEmpty) continue;

      final cells = row.querySelectorAll('td');
      final replies = cells.length >= 2 ? cells[1].text.trim() : '';
      final author = cells.length >= 3 ? cells[2].text.trim() : '';
      final time = cells.length >= 4 ? cells[3].text.trim() : '';

      items.add(
        WenkuReviewItem(
          title: title,
          author: author,
          replies: replies,
          time: time,
          url: baseUri.resolve(href).toString(),
        ),
      );
    }
    return items;
  }

  /// Parses `reviewshow.php?rid=...` into clean native thread posts (main post + replies).
  Future<List<WenkuReviewPost>> fetchReviewThread(
    BookSource source,
    String threadUrl,
  ) async {
    final (html, _) = await engine.fetchHtmlForSource(
      source,
      Uri.parse(threadUrl),
    );
    final doc = html_parser.parse(html);
    for (final el in doc.querySelectorAll('script, style')) {
      el.remove();
    }

    final posts = <WenkuReviewPost>[];
    final timeRegex = RegExp(r'\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}');

    // Each post in Wenku8 reviewshow.php sits in a 2-column table row:
    // left cell = user info (name, rank, join date, exp, score), right cell = body + time.
    for (final row in doc.querySelectorAll('table tr')) {
      final cells = row.children.where((c) => c.localName == 'td').toList();
      if (cells.length != 2) continue;

      final leftRaw = cells[0].innerHtml
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n');
      final leftText = html_parser.parseFragment(leftRaw).text ?? '';
      final rightCell = cells[1];
      if (!leftText.contains('加入日期') && !leftText.contains('经验')) continue;

      final authorLine = leftText
          .split(RegExp(r'[\r\n]+'))
          .map((s) => s.trim())
          .firstWhere(
            (s) =>
                s.isNotEmpty &&
                !s.contains('加入日期') &&
                !s.contains('普通会员') &&
                !s.contains('经验') &&
                !s.contains('积分') &&
                !s.contains('发送消息'),
            orElse: () => '匿名读者',
          );

      final rightRaw = rightCell.innerHtml
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n');
      final rightText = html_parser.parseFragment(rightRaw).text ?? '';
      final timeMatch = timeRegex.firstMatch(rightText);
      final time = timeMatch?.group(0) ?? '';

      final cleanedLines = rightText
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('发表于') && l != time)
          .toList();
      final body = cleanedLines.join('\n').trim();
      if (body.isEmpty) continue;

      posts.add(
        WenkuReviewPost(
          author: authorLine,
          content: body,
          time: time,
          floor: posts.length + 1,
        ),
      );
    }
    return posts;
  }

  String _extractNoticeMessage(String html, {required String fallback}) {
    final doc = html_parser.parse(html);
    for (final selector in ['.blockcontent', '#msgboard', '.msg', '#content']) {
      final text = doc.querySelector(selector)?.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text != null && text.isNotEmpty) {
        final cleaned = text
            .replaceAll(RegExp(r'如果您的浏览器没有自动跳转.*'), '')
            .replaceAll(RegExp(r'请点击这里.*'), '')
            .trim();
        if (cleaned.isNotEmpty) {
          return cleaned.length > 80 ? '${cleaned.substring(0, 80)}…' : cleaned;
        }
      }
    }
    return fallback;
  }
}
