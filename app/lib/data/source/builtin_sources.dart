import '../db/app_database.dart';
import '../models.dart';
import 'book_source_rule.dart';

class BuiltinBookSources {
  /// Built-in Source 1: 轻小说文库 (www.wenku8.net)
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
    accountActions: [
      SourceAction(
        label: '每日签到 / 领积分',
        url: 'https://www.wenku8.net/userdetail.php',
        icon: 'checkin',
      ),
      SourceAction(
        label: '官网云书架管理',
        url: 'https://www.wenku8.net/modules/article/bookcase.php',
        icon: 'shelf',
      ),
    ],
    bookActions: [
      SourceAction(
        label: '书评区',
        url: 'https://www.wenku8.net/modules/article/reviews.php?aid={{bookId}}',
        icon: 'review',
      ),
      SourceAction(
        label: '推荐本书',
        url: 'https://www.wenku8.net/modules/article/uservote.php?id={{bookId}}',
        icon: 'vote',
      ),
      SourceAction(
        label: '收藏回官网',
        url: 'https://www.wenku8.net/modules/article/addbookcase.php?bid={{bookId}}',
        icon: 'shelf',
      ),
      SourceAction(
        label: '举报 / 纠错',
        url: 'https://www.wenku8.net/newmessage.php?tosys=1&title=Book%20{{bookId}}',
        icon: 'report',
      ),
    ],
    discoverFeeds: {
      '最新更新':
          'https://www.wenku8.net/modules/article/toplist.php?sort=lastupdate&page={{page}}',
      '总排行榜':
          'https://www.wenku8.net/modules/article/toplist.php?sort=allvisit&page={{page}}',
      '月排行榜':
          'https://www.wenku8.net/modules/article/toplist.php?sort=monthvisit&page={{page}}',
      '总推荐榜':
          'https://www.wenku8.net/modules/article/toplist.php?sort=allvote&page={{page}}',
      '最新入库':
          'https://www.wenku8.net/modules/article/toplist.php?sort=postdate&page={{page}}',
      '完结轻小说':
          'https://www.wenku8.net/modules/article/articlelist.php?fullflag=1&page={{page}}',
      '动画化作品':
          'https://www.wenku8.net/modules/article/toplist.php?sort=anime&page={{page}}',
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

  /// Built-in Source 2: 轻之文库 (www.linovel.net)
  static const BookSourceRule linovelWebTemplate = BookSourceRule(
    id: 'linovel_web',
    name: '轻之文库',
    baseUrl: 'https://www.linovel.net',
    charset: 'utf-8',
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      'Referer': 'https://www.linovel.net/',
    },
    loginUrl: 'https://www.linovel.net/login',
    accountActions: [
      SourceAction(
        label: '轻之文库个人中心 / 签到',
        url: 'https://www.linovel.net/my',
        icon: 'checkin',
      ),
      SourceAction(
        label: '官网我的书架',
        url: 'https://www.linovel.net/my/bookshelf',
        icon: 'shelf',
      ),
    ],
    bookActions: [
      SourceAction(
        label: '官网书评与吐槽',
        url: '{{bookUrl}}#comment',
        icon: 'review',
      ),
      SourceAction(
        label: '应援 / 投墨水 / 收藏',
        url: '{{bookUrl}}',
        icon: 'vote',
      ),
    ],
    discoverFeeds: {
      '全部轻小说': 'https://www.linovel.net/cat/-1.html?page={{page}}',
      '精选推荐': 'https://www.linovel.net/cat/2000.html?page={{page}}',
      '新人新作': 'https://www.linovel.net/cat/9000.html?page={{page}}',
    },
    discoverList: '.rank-book-list .rank-book, .book-list .book-item',
    searchUrl: 'https://www.linovel.net/search?keyword={{key}}',
    searchMethod: 'GET',
    searchList: '.search-book-list .book-item, .rank-book-list .rank-book',
    searchTitle: '.book-name@text',
    searchAuthor: '.book-author@text',
    searchCover: 'img@src',
    searchBookUrl: 'a[href*="/book/"]@href',
    searchIntro: '.book-intro@text',
    detailTitle: 'h1.book-title, .book-title@text',
    detailAuthor: '.author-frame .name, .book-author@text',
    detailCover: '.book-cover img@src',
    detailIntro: '.about-text, .book-intro@text',
    tocList: '.section-list .chapter, .chapter-list .chapter',
    tocVolume: '.volume-title@text',
    tocTitle: 'a@text',
    tocChapterUrl: 'a@href',
    contentSelector: '.article-text, #chapter-content',
    contentImageSelector: 'img@src',
    contentRemoveSelectors: ['script', 'style', '.ad-box'],
  );

  static const List<BookSourceRule> allDefaults = [
    wenku8WebTemplate,
    linovelWebTemplate,
  ];

  static BookSource toBookSource(BookSourceRule rule) => BookSource(
    id: rule.id,
    name: rule.name,
    baseUrl: rule.baseUrl,
    ruleJson: rule.toPrettyJson(),
    enabled: true,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );

  /// Seeds built-in sources on first launch, adds missing new built-in sources,
  /// and upgrades older Wenku8 templates that lacked actions/feeds.
  static Future<void> seedIfEmpty(AppDatabase db) async {
    final existing = await db.getBookSources();
    final byId = {for (final s in existing) s.id: s};

    final oldWenku = byId['wenku8_web'];
    if (oldWenku == null) {
      await db.upsertBookSource(toBookSource(wenku8WebTemplate));
    } else {
      try {
        final parsed = BookSourceRule.fromJsonString(oldWenku.ruleJson);
        if (parsed.accountActions.isEmpty ||
            parsed.bookActions.isEmpty ||
            parsed.shelfUrl.isEmpty) {
          await db.upsertBookSource(toBookSource(wenku8WebTemplate));
        }
      } catch (_) {}
    }

    if (!byId.containsKey('linovel_web')) {
      await db.upsertBookSource(toBookSource(linovelWebTemplate));
    }
  }
}
