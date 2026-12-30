import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import 'chinese_converter.dart';

enum ReaderThemePreset {
  milkWhite(
    id: 'milk',
    label: '奶白纸张',
    background: Color(0xFFF8F5EE),
    text: Color(0xFF26231F),
    secondary: Color(0xFF70685D),
  ),
  warmPaper(
    id: 'warm',
    label: '暖黄羊皮',
    background: Color(0xFFF2E8D5),
    text: Color(0xFF33291E),
    secondary: Color(0xFF7A6A55),
  ),
  eyeGreen(
    id: 'green',
    label: '护眼浅绿',
    background: Color(0xFFE7F0E4),
    text: Color(0xFF213022),
    secondary: Color(0xFF5A6E5C),
  ),
  darkInk(
    id: 'dark',
    label: '暗夜深墨',
    background: Color(0xFF17191C),
    text: Color(0xFFD9DCE0),
    secondary: Color(0xFF8B929B),
  );

  const ReaderThemePreset({
    required this.id,
    required this.label,
    required this.background,
    required this.text,
    required this.secondary,
  });

  final String id;
  final String label;
  final Color background;
  final Color text;
  final Color secondary;

  static ReaderThemePreset fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => milkWhite);
}

enum ReaderPageTurnMode {
  scroll(id: 'scroll', label: '上下滚动', desc: '整章连续滚动浏览'),
  slide(id: 'slide', label: '左右平滑', desc: '像实体书一样左右滑动翻页'),
  cover(id: 'cover', label: '点击覆盖', desc: '点击左右区域快速翻页'),
  none(id: 'none', label: '无动画', desc: '极速无动画切页，护眼省电');

  const ReaderPageTurnMode({
    required this.id,
    required this.label,
    required this.desc,
  });

  final String id;
  final String label;
  final String desc;

  bool get isPaged => this != ReaderPageTurnMode.scroll;

  static ReaderPageTurnMode fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => scroll);
}

class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 18.0,
    this.lineHeight = 1.75,
    this.paragraphSpacing = 12.0,
    this.horizontalPadding = 20.0,
    this.theme = ReaderThemePreset.milkWhite,
    this.fontFamilyId = 'system',
    this.pageTurnMode = ReaderPageTurnMode.scroll,
    this.firstLineIndent = true,
    this.tapToTurnPage = true,
    this.chineseConvert = ChineseConvertMode.none,
  });

  final double fontSize;
  final double lineHeight;
  final double paragraphSpacing;
  final double horizontalPadding;
  final ReaderThemePreset theme;
  final String fontFamilyId;
  final ReaderPageTurnMode pageTurnMode;
  final bool firstLineIndent;
  final bool tapToTurnPage;
  final ChineseConvertMode chineseConvert;

  /// Resolves [fontFamilyId] into a Flutter `TextStyle.fontFamily` value.
  /// Returns `null` for the system default font.
  String? get resolvedFontFamily {
    if (fontFamilyId.isEmpty || fontFamilyId == 'system') return null;
    return fontFamilyId;
  }

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? horizontalPadding,
    ReaderThemePreset? theme,
    String? fontFamilyId,
    ReaderPageTurnMode? pageTurnMode,
    bool? firstLineIndent,
    bool? tapToTurnPage,
    ChineseConvertMode? chineseConvert,
  }) => ReaderSettings(
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    horizontalPadding: horizontalPadding ?? this.horizontalPadding,
    theme: theme ?? this.theme,
    fontFamilyId: fontFamilyId ?? this.fontFamilyId,
    pageTurnMode: pageTurnMode ?? this.pageTurnMode,
    firstLineIndent: firstLineIndent ?? this.firstLineIndent,
    tapToTurnPage: tapToTurnPage ?? this.tapToTurnPage,
    chineseConvert: chineseConvert ?? this.chineseConvert,
  );

  static Future<ReaderSettings> load(AppDatabase db) async {
    final font = double.tryParse(await db.getSetting('reader.fontSize') ?? '');
    final height = double.tryParse(
      await db.getSetting('reader.lineHeight') ?? '',
    );
    final paraSpace = double.tryParse(
      await db.getSetting('reader.paragraphSpacing') ?? '',
    );
    final pad = double.tryParse(
      await db.getSetting('reader.horizontalPadding') ?? '',
    );
    final themeId = await db.getSetting('reader.theme');
    final fontFamilyId = await db.getSetting('reader.fontFamilyId');
    final pageTurnId = await db.getSetting('reader.pageTurnMode');
    final indentRaw = await db.getSetting('reader.firstLineIndent');
    final tapRaw = await db.getSetting('reader.tapToTurnPage');
    final zhRaw = await db.getSetting('reader.chineseConvert');

    return ReaderSettings(
      fontSize: (font ?? 18.0).clamp(14.0, 28.0),
      lineHeight: (height ?? 1.75).clamp(1.4, 2.2),
      paragraphSpacing: (paraSpace ?? 12.0).clamp(4.0, 28.0),
      horizontalPadding: (pad ?? 20.0).clamp(12.0, 36.0),
      theme: ReaderThemePreset.fromId(themeId),
      fontFamilyId: (fontFamilyId == null || fontFamilyId.isEmpty)
          ? 'system'
          : fontFamilyId,
      pageTurnMode: ReaderPageTurnMode.fromId(pageTurnId),
      firstLineIndent: indentRaw == null || indentRaw == 'true',
      tapToTurnPage: tapRaw == null || tapRaw == 'true',
      chineseConvert: ChineseConvertMode.fromId(zhRaw),
    );
  }

  Future<void> save(AppDatabase db) async {
    await db.setSetting('reader.fontSize', fontSize.toStringAsFixed(1));
    await db.setSetting('reader.lineHeight', lineHeight.toStringAsFixed(2));
    await db.setSetting(
      'reader.paragraphSpacing',
      paragraphSpacing.toStringAsFixed(1),
    );
    await db.setSetting(
      'reader.horizontalPadding',
      horizontalPadding.toStringAsFixed(1),
    );
    await db.setSetting('reader.theme', theme.id);
    await db.setSetting('reader.fontFamilyId', fontFamilyId);
    await db.setSetting('reader.pageTurnMode', pageTurnMode.id);
    await db.setSetting('reader.firstLineIndent', firstLineIndent ? 'true' : 'false');
    await db.setSetting('reader.tapToTurnPage', tapToTurnPage ? 'true' : 'false');
    await db.setSetting('reader.chineseConvert', chineseConvert.id);
  }
}
