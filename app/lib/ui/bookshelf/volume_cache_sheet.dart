import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';

/// Bottom sheet allowing users to select specific volumes of an online book
/// to pre-cache into `CacheManager` (still bounded by the user's LRU cap).
class VolumeCacheSheet extends StatefulWidget {
  const VolumeCacheSheet({
    super.key,
    required this.book,
    required this.chapters,
    required this.sourceEngine,
  });

  final Book book;
  final List<Chapter> chapters;
  final BookSourceEngine sourceEngine;

  @override
  State<VolumeCacheSheet> createState() => _VolumeCacheSheetState();
}

class _VolumeCacheSheetState extends State<VolumeCacheSheet> {
  final List<String> _volumeOrder = [];
  final Map<String, List<Chapter>> _byVolume = {};
  final Map<String, int> _cachedCounts = {};
  final Set<String> _selectedVolumes = {};

  bool _scanning = true;
  bool _downloading = false;
  bool _cancelled = false;
  int _doneCount = 0;
  int _totalToDownload = 0;
  String _statusText = '';

  @override
  void initState() {
    super.initState();
    for (final ch in widget.chapters) {
      if (!_byVolume.containsKey(ch.volumeName)) {
        _volumeOrder.add(ch.volumeName);
        _byVolume[ch.volumeName] = [];
      }
      _byVolume[ch.volumeName]!.add(ch);
    }
    _scanCachedState();
  }

  Future<void> _scanCachedState() async {
    final cache = widget.sourceEngine.cacheManager;
    final counts = <String, int>{};
    for (final vol in _volumeOrder) {
      var cached = 0;
      for (final ch in _byVolume[vol]!) {
        final key = 'chapter:${ch.id}:${ch.url}';
        if (await cache.getBytes(key, extension: '.txt') != null) {
          cached++;
        }
      }
      counts[vol] = cached;
    }
    if (!mounted) return;
    setState(() {
      _cachedCounts
        ..clear()
        ..addAll(counts);
      _scanning = false;
    });
  }

  Future<void> _startCaching() async {
    if (_downloading || _selectedVolumes.isEmpty) return;
    final queue = <Chapter>[];
    final cache = widget.sourceEngine.cacheManager;
    for (final vol in _volumeOrder) {
      if (!_selectedVolumes.contains(vol)) continue;
      for (final ch in _byVolume[vol]!) {
        final key = 'chapter:${ch.id}:${ch.url}';
        if (await cache.getBytes(key, extension: '.txt') == null) {
          queue.add(ch);
        }
      }
    }

    if (queue.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('所选分卷已全部缓存完毕')),
      );
      return;
    }

    setState(() {
      _downloading = true;
      _cancelled = false;
      _doneCount = 0;
      _totalToDownload = queue.length;
      _statusText = '准备缓存 ${queue.length} 章…';
    });

    var failed = 0;
    for (final ch in queue) {
      if (_cancelled || !mounted) break;
      setState(() => _statusText = '正在缓存：${ch.title}');
      try {
        await widget.sourceEngine.fetchChapterContent(widget.book, ch);
      } catch (_) {
        failed++;
      }
      if (!mounted) break;
      setState(() => _doneCount++);
      // Polite pacing to avoid triggering rate limits on source sites.
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }

    await _scanCachedState();
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _statusText = _cancelled
          ? '已停止（已缓存 $_doneCount / $_totalToDownload 章）'
          : failed == 0
              ? '缓存完成（共 $_doneCount 章）'
              : '缓存结束（成功 ${_doneCount - failed} 章，失败 $failed 章）';
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        _totalToDownload > 0 ? (_doneCount / _totalToDownload).clamp(0.0, 1.0) : 0.0;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '按卷离线预缓存',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: _downloading
                      ? null
                      : () {
                          setState(() {
                            if (_selectedVolumes.length == _volumeOrder.length) {
                              _selectedVolumes.clear();
                            } else {
                              _selectedVolumes.addAll(_volumeOrder);
                            }
                          });
                        },
                  child: Text(
                    _selectedVolumes.length == _volumeOrder.length ? '取消全选' : '全选',
                  ),
                ),
              ],
            ),
            Text(
              '预缓存章节仍保存在系统缓存目录并受容量上限管控，不会撑爆储存空间。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (_downloading || _statusText.isNotEmpty) ...[
              LinearProgressIndicator(value: _downloading ? progress : 1.0),
              const SizedBox(height: 6),
              Text(
                _downloading
                    ? '$_statusText（$_doneCount / $_totalToDownload）'
                    : _statusText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
            ],
            Flexible(
              child: _scanning
                  ? const SizedBox(
                      height: 160,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _volumeOrder.length,
                      itemBuilder: (context, index) {
                        final vol = _volumeOrder[index];
                        final total = _byVolume[vol]!.length;
                        final cached = _cachedCounts[vol] ?? 0;
                        final checked = _selectedVolumes.contains(vol);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(vol),
                          subtitle: Text('已缓存 $cached / $total 章'),
                          onChanged: _downloading
                              ? null
                              : (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selectedVolumes.add(vol);
                                    } else {
                                      _selectedVolumes.remove(vol);
                                    }
                                  });
                                },
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (_downloading)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _cancelled = true),
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('停止缓存'),
                    ),
                  )
                else
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _selectedVolumes.isEmpty ? null : _startCaching,
                      icon: const Icon(Icons.download_for_offline_outlined),
                      label: Text(
                        _selectedVolumes.isEmpty
                            ? '请先勾选要缓存的分卷'
                            : '开始缓存（已选 ${_selectedVolumes.length} 卷）',
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
