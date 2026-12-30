import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/stats/reading_stats_tracker.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/reader_page.dart';
import '../widgets/book_cover_image.dart';

class ReadingStatsPage extends StatefulWidget {
  const ReadingStatsPage({
    super.key,
    required this.db,
    required this.sourceEngine,
    required this.syncManager,
  });

  final AppDatabase db;
  final BookSourceEngine sourceEngine;
  final SyncManager syncManager;

  @override
  State<ReadingStatsPage> createState() => _ReadingStatsPageState();
}

class _ReadingStatsPageState extends State<ReadingStatsPage> {
  List<ShelfBookItem> _shelfItems = const [];
  Map<String, int> _dailyMinutes = const {};
  Bookmark? _latestBookmark;
  String _latestBookmarkBookTitle = '';
  int _bookmarkCount = 0;
  int _startedCount = 0;
  int _localCount = 0;
  int _onlineCount = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await widget.db.getShelfItems();
    final bookmarks = await widget.db.getActiveBookmarks();
    final daily = await ReadingStatsTracker.loadDailyMinutes(widget.db);
    final started = items.where((e) => e.progress != null).length;
    final local = items.where((e) => e.book.isLocal).length;

    Bookmark? latestBm;
    var latestTitle = '';
    if (bookmarks.isNotEmpty) {
      latestBm = bookmarks.first;
      final b = await widget.db.getBook(latestBm.bookId);
      latestTitle = b?.title ?? '';
    }

    if (!mounted) return;
    setState(() {
      _shelfItems = items;
      _dailyMinutes = daily;
      _latestBookmark = latestBm;
      _latestBookmarkBookTitle = latestTitle;
      _bookmarkCount = bookmarks.length;
      _startedCount = started;
      _localCount = local;
      _onlineCount = items.length - local;
      _loading = false;
    });
  }

  String _seasonBadge(DateTime dt) {
    final m = dt.month;
    if (m >= 3 && m <= 5) return '春 · SPRING';
    if (m >= 6 && m <= 8) return '夏 · SUMMER';
    if (m >= 9 && m <= 11) return '秋 · AUTUMN';
    return '冬 · WINTER';
  }

  String _formatHoursMinutes(int mins) {
    final h = mins ~/ 60;
    final m = mins % 60;
    return '$h:${m.toString().padLeft(2, '0')}';
  }

  String _formatDate(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayMins = ReadingStatsTracker.todayMinutes(_dailyMinutes, now: now);
    final weekMinsList =
        ReadingStatsTracker.currentWeekMinutes(_dailyMinutes, now: now);
    final weekTotal = weekMinsList.fold<int>(0, (a, b) => a + b);
    final streak = ReadingStatsTracker.consecutiveDays(_dailyMinutes, now: now);
    final recent = _shelfItems.where((e) => e.progress != null).take(20).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '阅读统计',
          style: TextStyle(
            fontFamily: 'SourceHanSerif',
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
              children: [
                // 1. 今日阅读卡片
                _TodayReadingCard(
                  todayMinutes: todayMins,
                  streakDays: streak,
                  weekDurationLabel: _formatHoursMinutes(weekTotal),
                  seasonLabel: _seasonBadge(now),
                ),
                const SizedBox(height: 12),
                // 2. 本周热力卡片
                _WeeklyHeatmapCard(
                  weekTotalMinutes: weekTotal,
                  dailyMinutes: weekMinsList,
                  todayWeekdayIndex: now.weekday - 1,
                ),
                const SizedBox(height: 12),
                // 3. 阅读日历卡片
                _MonthlyCalendarCard(
                  now: now,
                  dailyMinutes: _dailyMinutes,
                ),
                const SizedBox(height: 12),
                // 4. 今日摘录卡
                _ExcerptCard(
                  seasonLabel: _seasonBadge(now),
                  excerpt: _latestBookmark?.excerpt,
                  bookTitle: _latestBookmarkBookTitle,
                ),
                const SizedBox(height: 16),
                // 藏书汇总
                Row(
                  children: [
                    Expanded(
                      child: _StatCard(
                        label: '书架藏书',
                        value: '${_shelfItems.length}',
                        sub: '在线 $_onlineCount · 本地 $_localCount',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatCard(
                        label: '正在阅读',
                        value: '$_startedCount',
                        sub: '已记录阅读进度',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatCard(
                        label: '收藏书签',
                        value: '$_bookmarkCount',
                        sub: '跨书签汇总',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  '最近阅读记录',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                if (recent.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('还没有阅读记录，从书架或发现页打开一本书开始阅读吧。'),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < recent.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _buildRecentTile(recent[i]),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildRecentTile(ShelfBookItem item) {
    final p = item.progress!;
    return ListTile(
      leading: SizedBox(
        width: 38,
        height: 52,
        child: BookCoverImage(
          title: item.book.title,
          coverUrl: item.book.coverUrl,
          sourceId: item.book.sourceId,
          sourceEngine: widget.sourceEngine,
          borderRadius: 6,
        ),
      ),
      title: Text(
        item.book.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '读至：${p.chapterTitle.isNotEmpty ? p.chapterTitle : '第 ${p.chapterIndex + 1} 章'} · ${_formatDate(p.updatedAt)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => ReaderPage(
            db: widget.db,
            book: item.book,
            sourceEngine: widget.sourceEngine,
            syncManager: widget.syncManager,
          ),
        ),
      ),
    );
  }
}

class _ColorStrip extends StatelessWidget {
  const _ColorStrip();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
      child: Row(
        children: const [
          Expanded(child: ColoredBox(color: Color(0xFFD88CA0), child: SizedBox(height: 4))),
          Expanded(child: ColoredBox(color: Color(0xFF4A8CC7), child: SizedBox(height: 4))),
          Expanded(child: ColoredBox(color: Color(0xFFD9A353), child: SizedBox(height: 4))),
          Expanded(child: ColoredBox(color: Color(0xFF2E7D73), child: SizedBox(height: 4))),
        ],
      ),
    );
  }
}

class _TodayReadingCard extends StatelessWidget {
  const _TodayReadingCard({
    required this.todayMinutes,
    required this.streakDays,
    required this.weekDurationLabel,
    required this.seasonLabel,
  });

  final int todayMinutes;
  final int streakDays;
  final String weekDurationLabel;
  final String seasonLabel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_stories_rounded, size: 18, color: cs.primary),
                        const SizedBox(width: 6),
                        const Text(
                          '今日阅读',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: cs.primary.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        seasonLabel,
                        style: TextStyle(
                          fontSize: 10,
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '$todayMinutes',
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('分钟', style: TextStyle(color: cs.onSurfaceVariant)),
                    const Spacer(),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '$streakDays 天',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                        ),
                        Text(
                          '连续阅读',
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                    const SizedBox(width: 20),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          weekDurationLabel,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                        ),
                        Text(
                          '本周时长',
                          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const _ColorStrip(),
        ],
      ),
    );
  }
}

class _WeeklyHeatmapCard extends StatelessWidget {
  const _WeeklyHeatmapCard({
    required this.weekTotalMinutes,
    required this.dailyMinutes,
    required this.todayWeekdayIndex,
  });

  final int weekTotalMinutes;
  final List<int> dailyMinutes;
  final int todayWeekdayIndex;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    final maxVal = dailyMinutes.fold<int>(1, (a, b) => a > b ? a : b);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.local_fire_department_outlined, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    const Text(
                      '本周热力',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    Text(
                      '共 $weekTotalMinutes 分钟',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 68,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                width: 22,
                                height: dailyMinutes[i] == 0
                                    ? 6
                                    : (12 + (dailyMinutes[i] / maxVal) * 34),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  color: dailyMinutes[i] == 0
                                      ? (i == todayWeekdayIndex
                                          ? cs.primary.withValues(alpha: 0.35)
                                          : cs.outlineVariant.withValues(alpha: 0.5))
                                      : cs.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                labels[i],
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: i == todayWeekdayIndex
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: i == todayWeekdayIndex
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const _ColorStrip(),
        ],
      ),
    );
  }
}

class _MonthlyCalendarCard extends StatelessWidget {
  const _MonthlyCalendarCard({
    required this.now,
    required this.dailyMinutes,
  });

  final DateTime now;
  final Map<String, int> dailyMinutes;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final firstWeekdayOffset = DateTime(now.year, now.month, 1).weekday - 1;
    final totalCells = firstWeekdayOffset + daysInMonth;

    Color cellColor(int minutes) {
      if (minutes <= 0) return cs.outlineVariant.withValues(alpha: 0.35);
      if (minutes < 15) return cs.primary.withValues(alpha: 0.35);
      if (minutes < 45) return cs.primary.withValues(alpha: 0.65);
      return cs.primary;
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_month_outlined, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    Text(
                      '阅读日历 · ${now.year} 年 ${now.month} 月',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: 1.8,
                  ),
                  itemCount: totalCells,
                  itemBuilder: (context, idx) {
                    if (idx < firstWeekdayOffset) return const SizedBox.shrink();
                    final day = idx - firstWeekdayOffset + 1;
                    final key = ReadingStatsTracker.dateKey(
                      DateTime(now.year, now.month, day),
                    );
                    final mins = dailyMinutes[key] ?? 0;
                    final isToday = day == now.day;
                    return Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: cellColor(mins),
                        border: isToday
                            ? Border.all(color: cs.primary, width: 1.5)
                            : null,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('少 ', style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
                    for (final alpha in [0.2, 0.4, 0.7, 1.0])
                      Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: cs.primary.withValues(alpha: alpha),
                        ),
                      ),
                    Text(' 多', style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
          const _ColorStrip(),
        ],
      ),
    );
  }
}

class _ExcerptCard extends StatelessWidget {
  const _ExcerptCard({
    required this.seasonLabel,
    required this.excerpt,
    required this.bookTitle,
  });

  final String seasonLabel;
  final String? excerpt;
  final String bookTitle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.format_quote_rounded, size: 18, color: cs.primary),
                        const SizedBox(width: 6),
                        const Text(
                          '今日摘录',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    Text(
                      seasonLabel,
                      style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: cs.primary, width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        excerpt ?? '在阅读中留下喜欢的句子或书签，这里会展示你的最新摘录。',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (bookTitle.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '——《$bookTitle》',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const _ColorStrip(),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.sub,
  });

  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
            Text(
              value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
