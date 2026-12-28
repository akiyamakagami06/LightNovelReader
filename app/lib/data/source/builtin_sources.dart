import '../db/app_database.dart';
import '../models.dart';
import 'book_source_rule.dart';

class BuiltinBookSources {
  /// Public web-page template for Wenku8 (user-editable in the Sources tab
  /// if domain, cookies, or page HTML structure changes).
  static const BookSourceRule wenku8WebTemplate = BookSourceRule(
    id: 'wenku8_web',
    name: '轻小说文库（公开网页模板）',
    baseUrl: 'https://www.wenku8.net',
    charset: 'gbk',
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
    },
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

  /// Seeds default source templates only when the database has no sources yet.
  static Future<void> seedIfEmpty(AppDatabase db) async {
    final existing = await db.getBookSources();
    if (existing.isNotEmpty) return;
    await db.upsertBookSource(toBookSource(wenku8WebTemplate));
  }
}
