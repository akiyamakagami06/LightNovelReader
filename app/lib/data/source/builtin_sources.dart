import '../db/app_database.dart';
import '../models.dart';
import 'book_source_rule.dart';

class BuiltinBookSources {
  /// Public web-page template for Wenku8 (www.wenku8.net).
  /// Includes discover feeds (最新更新 / 总排行榜 / 月排行榜 / 完结轻小说) and login endpoint.
  static const BookSourceRule wenku8WebTemplate = BookSourceRule(
    id: 'wenku8_web',
    name: '轻小说文库',
    baseUrl: 'https://www.wenku8.net',
    charset: 'gbk',
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      'Referer': 'https://www.wenku8.net/',
    },
    loginUrl: 'https://www.wenku8.net/login.php?do=submit',
    shelfUrl: 'https://www.wenku8.net/modules/article/bookcase.php',
    discoverFeeds: {
      '最新更新':
          'https://www.wenku8.net/modules/article/toplist.php?sort=lastupdate&page={{page}}',
      '总排行榜':
          'https://www.wenku8.net/modules/article/toplist.php?sort=allvisit&page={{page}}',
      '月排行榜':
          'https://www.wenku8.net/modules/article/toplist.php?sort=monthvisit&page={{page}}',
      '完结轻小说':
          'https://www.wenku8.net/modules/article/articlelist.php?fullflag=1&page={{page}}',
    },
    discoverList: '#content table.grid td > div',
    searchUrl:
        'https://www.wenku8.net/modules/article/search.php?searchtype=articlename&searchkey={{key}}',
    searchMethod: 'GET',
    searchList: '#content table.grid td > div',
    searchTitle: 'b a@text',
    searchAuthor: 'div > p[0]@text',
    searchCover: 'img@src',
    searchBookUrl: 'b a@href',
    searchIntro: 'div > p[2]@text',
    detailTitle: '#content table span b@text',
    detailAuthor: '#content table td@text',
    detailCover: '#content table img@src',
    detailIntro: '#content span[style*="font-size:14px"]@text',
    tocUrl: 'a[href*="index.htm"]@href',
    tocList: 'table.css td',
    tocVolume: 'td.vcss@text',
    tocTitle: 'a@text',
    tocChapterUrl: 'a@href',
    contentSelector: '#content',
    contentImageSelector: 'img@src',
    contentRemoveSelectors: ['#contentdp', 'ul#contentdp', 'script', 'style'],
  );

  static BookSource toBookSource(BookSourceRule rule) => BookSource(
    id: rule.id,
    name: rule.name,
    baseUrl: rule.baseUrl,
    ruleJson: rule.toPrettyJson(),
    enabled: true,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );

  /// Seeds default Wenku8 template when empty, and upgrades an older template
  /// that lacked `discoverFeeds` or `loginUrl`.
  static Future<void> seedIfEmpty(AppDatabase db) async {
    final existing = await db.getBookSources();
    if (existing.isEmpty) {
      await db.upsertBookSource(toBookSource(wenku8WebTemplate));
      return;
    }
    final oldWenku = existing.where((s) => s.id == 'wenku8_web').firstOrNull;
    if (oldWenku != null) {
      try {
        final parsed = BookSourceRule.fromJsonString(oldWenku.ruleJson);
        if (parsed.discoverFeeds.isEmpty ||
            parsed.loginUrl.isEmpty ||
            parsed.shelfUrl.isEmpty) {
          await db.upsertBookSource(toBookSource(wenku8WebTemplate));
        }
      } catch (_) {}
    }
  }
}
