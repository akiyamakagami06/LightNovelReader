import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_rule.dart';
import '../../data/source/builtin_sources.dart';

class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  List<BookSource> _sources = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.db.getBookSources();
    if (!mounted) return;
    setState(() {
      _sources = list;
      _loading = false;
    });
  }

  Future<void> _openJsonEditor({BookSource? existing}) async {
    final controller = TextEditingController(
      text: existing?.ruleJson ?? BuiltinBookSources.wenku8WebTemplate.toPrettyJson(),
    );
    String? errorText;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? '导入自定义书源（JSON）' : '编辑书源：${existing.name}'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '支持填写任意公开小说站的搜索、目录与正文 CSS 选择器规则（格式：选择器@属性）。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  maxLines: 14,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    errorText: errorText,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final rule = BookSourceRule.fromJsonString(controller.text);
                  await widget.db.upsertBookSource(
                    BookSource(
                      id: rule.id,
                      name: rule.name,
                      baseUrl: rule.baseUrl,
                      ruleJson: rule.toPrettyJson(),
                      enabled: existing?.enabled ?? true,
                      updatedAt: DateTime.now().millisecondsSinceEpoch,
                    ),
                  );
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  setDialogState(() => errorText = 'JSON 校验失败：$e');
                }
              },
              child: const Text('保存书源'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (saved == true) {
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('书源已保存')),
      );
    }
  }

  Future<void> _restoreBuiltin() async {
    for (final rule in BuiltinBookSources.allDefaults) {
      await widget.db.upsertBookSource(BuiltinBookSources.toBookSource(rule));
    }
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已恢复内置书源（轻小说文库、轻之文库）')),
    );
  }

  Future<void> _toggleEnabled(BookSource source, bool value) async {
    await widget.db.upsertBookSource(
      BookSource(
        id: source.id,
        name: source.name,
        baseUrl: source.baseUrl,
        ruleJson: source.ruleJson,
        enabled: value,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await _reload();
  }

  Future<void> _deleteSource(BookSource source) async {
    await widget.db.deleteBookSource(source.id);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '书源管理',
          style: TextStyle(
            fontFamily: 'SourceHanSerif',
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '恢复默认文库模板',
            onPressed: _restoreBuiltin,
            icon: const Icon(Icons.restore_rounded),
          ),
          IconButton(
            tooltip: '导入自定义书源 JSON',
            onPressed: () => _openJsonEditor(),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _sources.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('还没有配置任何书源'),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _restoreBuiltin,
                        icon: const Icon(Icons.restore_rounded),
                        label: const Text('载入默认文库模板'),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
                  itemCount: _sources.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final source = _sources[index];
                    return Card(
                      child: ListTile(
                        title: Text(source.name),
                        subtitle: Text(
                          source.baseUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        leading: Switch(
                          value: source.enabled,
                          onChanged: (v) => _toggleEnabled(source, v),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: '编辑 JSON 规则',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _openJsonEditor(existing: source),
                            ),
                            IconButton(
                              tooltip: '删除书源',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => _deleteSource(source),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
