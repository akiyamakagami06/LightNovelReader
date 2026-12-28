import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';

enum ReaderThemePreset {
  milkWhite(
    id: 'milk',
    label: '奶白纸张',
    background: Color(0xFFF8F5EE),
    text: Color(0xFF26231F),
    secondary: Color(0xFF70685D),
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

class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 18.0,
    this.lineHeight = 1.75,
    this.horizontalPadding = 20.0,
    this.theme = ReaderThemePreset.milkWhite,
  });

  final double fontSize;
  final double lineHeight;
  final double horizontalPadding;
  final ReaderThemePreset theme;

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    double? horizontalPadding,
    ReaderThemePreset? theme,
  }) => ReaderSettings(
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    horizontalPadding: horizontalPadding ?? this.horizontalPadding,
    theme: theme ?? this.theme,
  );

  static Future<ReaderSettings> load(AppDatabase db) async {
    final font = double.tryParse(await db.getSetting('reader.fontSize') ?? '');
    final height = double.tryParse(
      await db.getSetting('reader.lineHeight') ?? '',
    );
    final pad = double.tryParse(
      await db.getSetting('reader.horizontalPadding') ?? '',
    );
    final themeId = await db.getSetting('reader.theme');
    return ReaderSettings(
      fontSize: (font ?? 18.0).clamp(14.0, 28.0),
      lineHeight: (height ?? 1.75).clamp(1.4, 2.2),
      horizontalPadding: (pad ?? 20.0).clamp(12.0, 36.0),
      theme: ReaderThemePreset.fromId(themeId),
    );
  }

  Future<void> save(AppDatabase db) async {
    await db.setSetting('reader.fontSize', fontSize.toStringAsFixed(1));
    await db.setSetting('reader.lineHeight', lineHeight.toStringAsFixed(2));
    await db.setSetting(
      'reader.horizontalPadding',
      horizontalPadding.toStringAsFixed(1),
    );
    await db.setSetting('reader.theme', theme.id);
  }
}
