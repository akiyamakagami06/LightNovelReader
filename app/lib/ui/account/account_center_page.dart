import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/book_source_rule.dart';
import '../../data/source/wenku_native_service.dart';
import '../discover/web_action_page.dart';
import '../discover/web_login_page.dart';

/// Unified multi-source account center: each book source keeps its own
/// independent local session and can be switched freely at the top.
class AccountCenterPage extends StatefulWidget {
  const AccountCenterPage({
    super.key,
    required this.db,
    required this.engine,
    this.initialSourceId,
    this.onShelfChanged,
  });

  final AppDatabase db;
  final BookSourceEngine engine;
  final String? initialSourceId;
  final VoidCallback? onShelfChanged;

  @override
  State<AccountCenterPage> createState() => _AccountCenterPageState();
}

class _AccountCenterPageState extends State<AccountCenterPage> {
  List<BookSource> _sources = const [];
  Map<String, bool> _loginMap = const {};
  BookSource? _selected;

  WenkuProfile? _wenkuProfile;
  bool _loadingProfile = false;
  bool _syncingShelf = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  Future<void> _loadSources() async {
    final all = await widget.db.getBookSources();
    final enabled = all.where((s) => s.enabled).toList();
    final loginMap = <String, bool>{};
    for (final s in enabled) {
      loginMap[s.id] = await widget.engine.hasCookie(s.id);
    }

    BookSource? next = _selected;
    if (next == null && widget.initialSourceId != null) {
      next = enabled.where((s) => s.id == widget.initialSourceId).firstOrNull;
    }
    if (next == null || !enabled.any((s) => s.id == next!.id)) {
      next = enabled.firstOrNull;
    }

    if (!mounted) return;
    setState(() {
      _sources = enabled;
      _loginMap = loginMap;
      _selected = next;
    });

    if (next != null && next.id == 'wenku8_web' && (loginMap[next.id] ?? false)) {
      await _refreshWenkuProfile(next);
    }
  }

  Future<void> _selectSource(BookSource source) async {
    setState(() {
      _selected = source;
      _wenkuProfile = null;
      _statusMsg = null;
    });
    if (source.id == 'wenku8_web' && (_loginMap[source.id] ?? false)) {
      await _refreshWenkuProfile(source);
    }
  }

  Future<void> _refreshWenkuProfile(BookSource source) async {
    setState(() {
      _loadingProfile = true;
      _statusMsg = null;
    });
    try {
      final profile = await WenkuNativeService(widget.engine).fetchProfile(source);
      if (!mounted) return;
      setState(() => _wenkuProfile = profile);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = '$e'.replaceFirst('FormatException: ', '');
      });
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _dailyCheckIn(BookSource source) async {
    setState(() {
      _loadingProfile = true;
      _statusMsg = null;
    });
    try {
      final res = await WenkuNativeService(widget.engine).dailyCheckIn(source);
      if (!mounted) return;
      setState(() {
        _wenkuProfile = res.profile;
        _statusMsg = res.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = '打卡失败：${'$e'.replaceFirst('FormatException: ', '')}';
      });
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _openWebLogin(BookSource source) async {
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final startUrl = rule.loginUrl.isNotEmpty
        ? rule.loginUrl.replaceFirst('?do=submit', '')
        : rule.baseUrl;
    final result = await Navigator.of(context).push<WebLoginResult>(
      MaterialPageRoute<WebLoginResult>(
        builder: (context) => WebLoginPage(
          title: '${source.name} · 网页登录',
          initialUrl: startUrl,
        ),
      ),
    );
    if (result != null) {
      await widget.engine.saveCookie(
        source.id,
        result.cookie,
        userAgent: result.userAgent,
      );
      await _loadSources();
    }
  }

  Future<void> _syncCloudShelf(BookSource source) async {
    setState(() {
      _syncingShelf = true;
      _statusMsg = null;
    });
    try {
      final count = await widget.engine.syncRemoteShelf(source);
      widget.onShelfChanged?.call();
      if (!mounted) return;
      setState(() {
        _statusMsg = count > 0
            ? '云书架同步成功：已同步 $count 本轻小说到本地书架'
            : '未在云书架中发现收藏书籍，请确认官网已收藏且登录有效';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMsg = '同步失败：${'$e'.replaceFirst('FormatException: ', '')}';
      });
    } finally {
      if (mounted) setState(() => _syncingShelf = false);
    }
  }

  Future<void> _logoutCurrent(BookSource source) async {
    await widget.engine.clearCookie(source.id);
    setState(() {
      _wenkuProfile = null;
      _statusMsg = '已退出「${source.name}」账号（其他书源登录不受影响）';
    });
    await _loadSources();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final loggedIn = selected != null && (_loginMap[selected.id] ?? false);
    BookSourceRule? rule;
    if (selected != null) {
      try {
        rule = BookSourceRule.fromJsonString(selected.ruleJson);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '书源账号中心',
          style: TextStyle(
            fontFamily: 'SourceHanSerif',
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: _sources.isEmpty
          ? const Center(child: Text('暂无已启用的书源'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                Text(
                  '切换书源账号（各书源登录态相互独立，可同时在线）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final src in _sources)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: Icon(
                              (_loginMap[src.id] ?? false)
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 16,
                            ),
                            label: Text(src.name),
                            selected: selected?.id == src.id,
                            onSelected: (_) => _selectSource(src),
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected != null) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                selected.name,
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Spacer(),
                              Chip(
                                label: Text(loggedIn ? '已登录' : '未登录'),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            selected.baseUrl,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const Divider(height: 24),
                          if (selected.id == 'wenku8_web' && loggedIn) ...[
                            if (_loadingProfile)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: LinearProgressIndicator(),
                              )
                            else if (_wenkuProfile != null) ...[
                              Text(
                                'UID / ${_wenkuProfile!.uid}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _wenkuProfile!.username,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (_wenkuProfile!.rank.isNotEmpty)
                                    _wenkuProfile!.rank,
                                  if (_wenkuProfile!.score.isNotEmpty)
                                    '${_wenkuProfile!.score} 积分',
                                  if (_wenkuProfile!.experience.isNotEmpty)
                                    '${_wenkuProfile!.experience} 经验',
                                ].join(' · '),
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              if (_wenkuProfile!.maxShelf.isNotEmpty ||
                                  _wenkuProfile!.dailyVotes.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (_wenkuProfile!.maxShelf.isNotEmpty)
                                      '云书架上限：${_wenkuProfile!.maxShelf}',
                                    if (_wenkuProfile!.dailyVotes.isNotEmpty)
                                      '每日推荐：${_wenkuProfile!.dailyVotes} 次',
                                  ].join(' · '),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                              const SizedBox(height: 12),
                            ],
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: _loadingProfile
                                      ? null
                                      : () => _dailyCheckIn(selected),
                                  icon: const Icon(
                                    Icons.event_available_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('每日签到'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _loadingProfile
                                      ? null
                                      : () => _refreshWenkuProfile(selected),
                                  icon: const Icon(Icons.refresh_rounded, size: 18),
                                  label: const Text('刷新资料'),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: () => _openWebLogin(selected),
                                  icon: const Icon(Icons.public_rounded, size: 18),
                                  label: const Text('重新验证'),
                                ),
                              ],
                            ),
                          ] else ...[
                            Text(
                              loggedIn
                                  ? '官网会话已保存在本机，过期后可重新登录；退出账号会清除本机当前书源会话。'
                                  : '尚未登录「${selected.name}」，点击下方按钮在内置网页完成登录。',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () => _openWebLogin(selected),
                              icon: const Icon(Icons.public_rounded, size: 18),
                              label: Text(loggedIn ? '重新验证 / 登录' : '前往内置网页登录'),
                            ),
                          ],
                          if (_statusMsg != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _statusMsg!,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (rule != null && rule.shelfUrl.isNotEmpty && loggedIn) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.cloud_download_outlined),
                        title: const Text('云书架同步'),
                        subtitle: const Text('把官网收藏的轻小说一键同步到本机书架'),
                        trailing: _syncingShelf
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: _syncingShelf
                            ? null
                            : () => _syncCloudShelf(selected),
                      ),
                    ),
                  ],
                  if (rule != null && rule.accountActions.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Column(
                        children: [
                          for (final act in rule.accountActions)
                            ListTile(
                              leading: const Icon(Icons.event_available_rounded),
                              title: Text(act.label),
                              subtitle: Text('${selected.name} 站点功能'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (context) => WebActionPage(
                                    title: '${selected.name} · ${act.label}',
                                    url: act.url,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (loggedIn) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => _logoutCurrent(selected),
                      icon: const Icon(Icons.logout_rounded),
                      label: Text('退出「${selected.name}」账号'),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}
