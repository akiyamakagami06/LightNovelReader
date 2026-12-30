import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../reader/font_manager.dart';
import '../reader/reader_preferences.dart';

class FontSettingsPage extends StatefulWidget {
  const FontSettingsPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<FontSettingsPage> createState() => _FontSettingsPageState();
}

class _FontSettingsPageState extends State<FontSettingsPage> {
  ReaderSettings _settings = const ReaderSettings();
  Map<String, bool> _downloaded = const {};
  List<FontOption> _customFonts = const [];
  String? _downloadingId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await FontManager.ensureAllLocalFontsLoaded();
    final settings = await ReaderSettings.load(widget.db);
    final dlMap = <String, bool>{};
    for (final opt in FontManager.downloadableCatalog) {
      dlMap[opt.id] = await FontManager.isCatalogFontDownloaded(opt);
    }
    final custom = await FontManager.listImportedCustomFonts();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _downloaded = dlMap;
      _customFonts = custom;
      _loading = false;
    });
  }

  Future<void> _selectFont(String fontId) async {
    final next = _settings.copyWith(fontFamilyId: fontId);
    setState(() => _settings = next);
    await next.save(widget.db);
  }

  Future<void> _downloadFont(FontOption opt) async {
    setState(() => _downloadingId = opt.id);
    try {
      await FontManager.downloadCatalogFont(opt);
      await _selectFont(opt.id);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已下载并切换到「${opt.label}」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'.replaceFirst('FormatException: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _importLocalFont() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['ttf', 'otf'],
      );
      if (files.isEmpty) return;
      final picked = files.first;
      final bytes = await picked.readAsBytes();
      final opt = await FontManager.importCustomFontBytes(
        originalFileName: picked.name,
        bytes: bytes,
      );
      await _selectFont(opt.id);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入并切换到「${opt.label}」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导入失败：${'$e'.replaceFirst('FormatException: ', '')}'),
        ),
      );
    }
  }

  Future<void> _deleteFont(FontOption opt) async {
    if (opt.fileName == null) return;
    await FontManager.deleteLocalFontFile(opt.fileName!);
    if (_settings.fontFamilyId == opt.id) {
      await _selectFont('system');
    }
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已删除本地字体「${opt.label}」')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _settings.theme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('字体管理'),
        actions: [
          TextButton.icon(
            onPressed: _importLocalFont,
            icon: const Icon(Icons.upload_file_rounded, size: 18),
            label: const Text('导入字体'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
              children: [
                // Live preview card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前字体：${FontManager.labelForFontId(_settings.fontFamilyId)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.secondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '　　春日的光，落在微暖的书页上。微风拂过樱花树梢，少年合上手中的轻小说，望向远方澄澈的天空。',
                        style: TextStyle(
                          fontFamily: _settings.resolvedFontFamily,
                          fontSize: _settings.fontSize,
                          height: _settings.lineHeight,
                          color: palette.text,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '内置与系统字体（开箱即用）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < FontManager.builtinFonts.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _buildSelectableTile(FontManager.builtinFonts[i]),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '更多开源字体（点击一键下载）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < FontManager.downloadableCatalog.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _buildDownloadableTile(FontManager.downloadableCatalog[i]),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '本机导入的字体（.ttf / .otf）',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _importLocalFont,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('选择文件'),
                    ),
                  ],
                ),
                if (_customFonts.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '还没有导入过本机字体。你可以从手机文件管理器导入任意 .ttf 或 .otf 字体文件。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < _customFonts.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _buildCustomTile(_customFonts[i]),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildSelectableTile(FontOption opt) {
    final selected = _settings.fontFamilyId == opt.id;
    return ListTile(
      title: Text(
        opt.label,
        style: TextStyle(
          fontFamily: opt.flutterFamily,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(opt.description),
      trailing: selected
          ? Icon(
              Icons.check_circle_rounded,
              color: Theme.of(context).colorScheme.primary,
            )
          : const Icon(Icons.circle_outlined, size: 20),
      onTap: () => _selectFont(opt.id),
    );
  }

  Widget _buildDownloadableTile(FontOption opt) {
    final isDownloaded = _downloaded[opt.id] ?? false;
    final isBusy = _downloadingId == opt.id;
    final selected = _settings.fontFamilyId == opt.id;

    return ListTile(
      title: Text(
        opt.label,
        style: TextStyle(
          fontFamily: isDownloaded ? opt.flutterFamily : null,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(
        '${opt.description}${opt.sizeLabel != null ? ' · ${opt.sizeLabel}' : ''}',
      ),
      trailing: isBusy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : isDownloaded
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    else
                      const Icon(Icons.circle_outlined, size: 20),
                    IconButton(
                      tooltip: '删除字体文件',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      onPressed: () => _deleteFont(opt),
                    ),
                  ],
                )
              : FilledButton.tonal(
                  onPressed: _downloadingId == null
                      ? () => _downloadFont(opt)
                      : null,
                  child: const Text('下载'),
                ),
      onTap: isDownloaded ? () => _selectFont(opt.id) : null,
    );
  }

  Widget _buildCustomTile(FontOption opt) {
    final selected = _settings.fontFamilyId == opt.id;
    return ListTile(
      title: Text(
        opt.label,
        style: TextStyle(
          fontFamily: opt.flutterFamily,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(opt.description),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected)
            Icon(
              Icons.check_circle_rounded,
              color: Theme.of(context).colorScheme.primary,
            )
          else
            const Icon(Icons.circle_outlined, size: 20),
          IconButton(
            tooltip: '删除字体',
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
            onPressed: () => _deleteFont(opt),
          ),
        ],
      ),
      onTap: () => _selectFont(opt.id),
    );
  }
}
