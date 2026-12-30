import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class FontOption {
  const FontOption({
    required this.id,
    required this.label,
    required this.description,
    this.isBundled = false,
    this.isCustomFile = false,
    this.fileName,
    this.sizeLabel,
    this.downloadUrls = const [],
    this.archiveEntry,
  });

  /// Flutter font family name (or `'system'` for platform default).
  final String id;
  final String label;
  final String description;
  final bool isBundled;
  final bool isCustomFile;
  final String? fileName;
  final String? sizeLabel;
  final List<String> downloadUrls;
  final String? archiveEntry;

  String? get flutterFamily => id == 'system' ? null : id;
}

/// Manages built-in bundled fonts (思源宋体 / 霞鹜文楷), downloadable open-source
/// reading fonts, and user-imported local `.ttf` / `.otf` files.
class FontManager {
  FontManager._();

  static final Set<String> _loadedDynamicFamilies = <String>{};

  static const List<FontOption> builtinFonts = [
    FontOption(
      id: 'system',
      label: '系统默认黑体',
      description: '跟随手机系统默认字体，清晰省空间',
      isBundled: true,
    ),
    FontOption(
      id: 'SourceHanSerif',
      label: '思源宋体（已内置）',
      description: '经典出版物宋体，长篇轻小说耐读有书卷感',
      isBundled: true,
    ),
    FontOption(
      id: 'LXGWWenKai',
      label: '霞鹜文楷（已内置）',
      description: '温润舒展的屏幕阅读楷体，轻小说口碑首选',
      isBundled: true,
    ),
    FontOption(
      id: 'serif',
      label: '系统衬线体',
      description: '调用系统内置衬线字体',
      isBundled: true,
    ),
    FontOption(
      id: 'monospace',
      label: '等宽字体',
      description: '字符等宽对齐，适合代码或表格内容',
      isBundled: true,
    ),
  ];

  static const List<FontOption> downloadableCatalog = [
    FontOption(
      id: 'SourceHanSansCN',
      label: '思源黑体',
      description: '简洁利落的现代无衬线简体黑体',
      fileName: 'SourceHanSansCN.otf',
      sizeLabel: '15.6 MB',
      downloadUrls: [
        'https://mirror.iscas.ac.cn/adobe-fonts/source-han-sans/Variable/OTF/Subset/SourceHanSansCN-VF.otf',
        'https://raw.githubusercontent.com/adobe-fonts/source-han-sans/2.005R/Variable/OTF/Subset/SourceHanSansCN-VF.otf',
      ],
    ),
    FontOption(
      id: 'ZhuqueFangsong',
      label: '朱雀仿宋',
      description: '轻盈秀雅的简体仿宋体，很有纸质轻小说质感',
      fileName: 'ZhuqueFangsong.ttf',
      sizeLabel: '5.5 MB',
      archiveEntry: 'ZhuqueFangsong-Regular.ttf',
      downloadUrls: [
        'https://github.com/TrionesType/zhuque/releases/download/v0.212/ZhuqueFangsong-v0.212.zip',
      ],
    ),
    FontOption(
      id: 'IansuiTC',
      label: '芫荽楷书（繁体）',
      description: '台湾字形温润楷书，看繁体日轻非常舒服',
      fileName: 'Iansui-Regular.ttf',
      sizeLabel: '9.0 MB',
      downloadUrls: [
        'https://raw.githubusercontent.com/ButTaiwan/iansui/v1.020/fonts/ttf/Iansui-Regular.ttf',
      ],
    ),
  ];

  static Future<Directory> fontsDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'custom_fonts'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Registers any downloaded or user-imported fonts stored on disk so Flutter
  /// can render them immediately by their family id.
  static Future<void> ensureAllLocalFontsLoaded() async {
    try {
      final dir = await fontsDir();
      if (!await dir.exists()) return;
      for (final entity in dir.listSync()) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (ext != '.ttf' && ext != '.otf') continue;
        final name = p.basename(entity.path);
        final familyId = familyIdForFileName(name);
        await _loadFontFileIntoFlutter(familyId, entity);
      }
    } catch (_) {
      // Ignore in widget tests where path_provider platform channel may not be mocked.
    }
  }

  static String familyIdForFileName(String fileName) {
    final catalogMatch = downloadableCatalog
        .where((f) => f.fileName == fileName)
        .firstOrNull;
    if (catalogMatch != null) return catalogMatch.id;
    final stem = p.basenameWithoutExtension(fileName);
    return 'custom_$stem';
  }

  static Future<void> _loadFontFileIntoFlutter(String familyId, File file) async {
    if (_loadedDynamicFamilies.contains(familyId)) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(familyId);
    loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loadedDynamicFamilies.add(familyId);
  }

  static Future<bool> isCatalogFontDownloaded(FontOption option) async {
    if (option.fileName == null) return false;
    final dir = await fontsDir();
    return File(p.join(dir.path, option.fileName!)).exists();
  }

  /// Downloads an open-source font from [option.downloadUrls], extracts if zip,
  /// saves to persistent fonts dir, and registers it with Flutter.
  static Future<void> downloadCatalogFont(
    FontOption option, {
    http.Client? client,
  }) async {
    if (option.fileName == null || option.downloadUrls.isEmpty) {
      throw const FormatException('该字体没有配置下载地址');
    }
    final httpClient = client ?? http.Client();
    Uint8List? downloaded;
    Object? lastError;

    try {
      for (final url in option.downloadUrls) {
        try {
          final resp = await httpClient
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 60));
          if (resp.statusCode == 200 && resp.bodyBytes.length > 10000) {
            downloaded = resp.bodyBytes;
            break;
          }
          lastError = 'HTTP ${resp.statusCode}';
        } catch (e) {
          lastError = e;
        }
      }
    } finally {
      if (client == null) httpClient.close();
    }

    if (downloaded == null) {
      throw FormatException('字体下载失败（$lastError），请稍后重试或手动导入 .ttf/.otf');
    }

    Uint8List fontBytes = downloaded;
    if (option.archiveEntry != null) {
      final archive = ZipDecoder().decodeBytes(downloaded);
      final target = archive.files
          .where(
            (f) =>
                f.isFile &&
                (f.name == option.archiveEntry ||
                    f.name.endsWith('/${option.archiveEntry}') ||
                    f.name.toLowerCase().endsWith('.ttf') ||
                    f.name.toLowerCase().endsWith('.otf')),
          )
          .firstOrNull;
      if (target == null) {
        throw const FormatException('字体压缩包中未找到有效字体文件');
      }
      fontBytes = Uint8List.fromList(target.content as List<int>);
    }

    final dir = await fontsDir();
    final outFile = File(p.join(dir.path, option.fileName!));
    await outFile.writeAsBytes(fontBytes, flush: true);
    await _loadFontFileIntoFlutter(option.id, outFile);
  }

  /// Imports a user-selected `.ttf` or `.otf` file into persistent storage.
  static Future<FontOption> importCustomFontBytes({
    required String originalFileName,
    required Uint8List bytes,
  }) async {
    final ext = p.extension(originalFileName).toLowerCase();
    if (ext != '.ttf' && ext != '.otf') {
      throw const FormatException('仅支持 .ttf 或 .otf 格式的字体文件');
    }
    final safeName = originalFileName.replaceAll(RegExp(r'[^\w.\-\u4e00-\u9fa5]'), '_');
    final dir = await fontsDir();
    final outFile = File(p.join(dir.path, safeName));
    await outFile.writeAsBytes(bytes, flush: true);
    final familyId = familyIdForFileName(safeName);
    await _loadFontFileIntoFlutter(familyId, outFile);
    return FontOption(
      id: familyId,
      label: p.basenameWithoutExtension(safeName),
      description: '已从本机导入（$safeName）',
      isCustomFile: true,
      fileName: safeName,
    );
  }

  /// Lists all user-imported fonts (excluding those already in [downloadableCatalog]).
  static Future<List<FontOption>> listImportedCustomFonts() async {
    final result = <FontOption>[];
    try {
      final dir = await fontsDir();
      if (!await dir.exists()) return result;
      final catalogFileNames = downloadableCatalog
          .map((e) => e.fileName)
          .whereType<String>()
          .toSet();
      for (final entity in dir.listSync()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final ext = p.extension(name).toLowerCase();
        if ((ext != '.ttf' && ext != '.otf') || catalogFileNames.contains(name)) {
          continue;
        }
        result.add(
          FontOption(
            id: familyIdForFileName(name),
            label: p.basenameWithoutExtension(name),
            description: '本机导入字体（$name）',
            isCustomFile: true,
            fileName: name,
          ),
        );
      }
    } catch (_) {}
    return result;
  }

  static Future<void> deleteLocalFontFile(String fileName) async {
    final dir = await fontsDir();
    final file = File(p.join(dir.path, fileName));
    if (await file.exists()) {
      await file.delete();
    }
  }

  static String labelForFontId(String fontFamilyId) {
    final builtin = builtinFonts.where((f) => f.id == fontFamilyId).firstOrNull;
    if (builtin != null) return builtin.label.replaceAll('（已内置）', '');
    final catalog = downloadableCatalog
        .where((f) => f.id == fontFamilyId)
        .firstOrNull;
    if (catalog != null) return catalog.label;
    if (fontFamilyId.startsWith('custom_')) {
      return fontFamilyId.substring('custom_'.length);
    }
    return fontFamilyId;
  }
}
