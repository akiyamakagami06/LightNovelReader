import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';

enum AppVisualStyle {
  paper(
    id: 'paper',
    label: '温润纸书',
    englishTag: 'BOOKSTORE PAPER',
    description: '宣纸米白与暖炭暗夜，搭配柔和细边与精装书脊阴影，久看不累眼。',
  ),
  minimal(
    id: 'minimal',
    label: '极简日系',
    englishTag: 'MINIMALIST',
    description: '大留白、极少边框与线条，弱化装饰，把视觉焦点完全留给封面与文字。',
  ),
  ambient(
    id: 'ambient',
    label: '封面氛围',
    englishTag: 'AMBIENT GALLERY',
    description: '顶部融入柔和封面主色光晕与毛玻璃层次，更有轻小说画廊氛围感。',
  );

  const AppVisualStyle({
    required this.id,
    required this.label,
    required this.englishTag,
    required this.description,
  });

  final String id;
  final String label;
  final String englishTag;
  final String description;

  static AppVisualStyle fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => paper);
}

enum MonetColorMode {
  original(id: 'original', label: '原色'),
  custom(id: 'custom', label: '自选配色');

  const MonetColorMode({required this.id, required this.label});

  final String id;
  final String label;

  static MonetColorMode fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => original);
}

class MonetPreset {
  const MonetPreset({
    required this.id,
    required this.name,
    required this.seed,
    required this.swatches,
  });

  final String id;
  final String name;
  final Color seed;
  final List<Color> swatches;

  static const List<MonetPreset> all = [
    MonetPreset(
      id: 'wusong',
      name: '雾松',
      seed: Color(0xFF2D6E5C),
      swatches: [Color(0xFF1F6652), Color(0xFF9DE6CC), Color(0xFFC9E4FA)],
    ),
    MonetPreset(
      id: 'qianhai',
      name: '浅海',
      seed: Color(0xFF22668D),
      swatches: [Color(0xFF206088), Color(0xFFBDE0FE), Color(0xFFE0D4FC)],
    ),
    MonetPreset(
      id: 'yuanwei',
      name: '鸢尾',
      seed: Color(0xFF66548C),
      swatches: [Color(0xFF63528A), Color(0xFFE5D4FF), Color(0xFFFFD6E5)],
    ),
    MonetPreset(
      id: 'yanzhi',
      name: '胭脂',
      seed: Color(0xFF8C4356),
      swatches: [Color(0xFF8A4256), Color(0xFFFFD1DC), Color(0xFFFFDFC4)],
    ),
    MonetPreset(
      id: 'maisui',
      name: '麦穗',
      seed: Color(0xFF82621A),
      swatches: [Color(0xFF7A5B14), Color(0xFFFFDA8A), Color(0xFFC9E8BE)],
    ),
    MonetPreset(
      id: 'shimo',
      name: '石墨',
      seed: Color(0xFF3E5E82),
      swatches: [Color(0xFF385A80), Color(0xFFCDE1FA), Color(0xFFEBD4FC)],
    ),
  ];

  static MonetPreset byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);
}

class AppThemeSettings {
  const AppThemeSettings({
    this.visualStyle = AppVisualStyle.paper,
    this.themeMode = ThemeMode.system,
    this.colorMode = MonetColorMode.original,
    this.presetId = 'wusong',
    this.customColorValue = 0xFF607D71,
  });

  final AppVisualStyle visualStyle;
  final ThemeMode themeMode;
  final MonetColorMode colorMode;
  final String presetId;
  final int customColorValue;

  Color get effectiveSeedColor {
    if (colorMode == MonetColorMode.original) {
      return switch (visualStyle) {
        AppVisualStyle.paper => const Color(0xFF4D6D6A),
        AppVisualStyle.minimal => const Color(0xFF2B5B84),
        AppVisualStyle.ambient => const Color(0xFF6355D8),
      };
    }
    if (presetId == 'custom') {
      return Color(customColorValue);
    }
    return MonetPreset.byId(presetId).seed;
  }

  String get seedHex {
    final argb = effectiveSeedColor.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0');
    return '#$rgb';
  }

  String get summaryLabel {
    final modeText = switch (themeMode) {
      ThemeMode.system => '跟随系统',
      ThemeMode.light => '浅色',
      ThemeMode.dark => '暗夜',
    };
    final colorText = colorMode == MonetColorMode.original
        ? '原色'
        : (presetId == 'custom' ? '自选 $seedHex' : MonetPreset.byId(presetId).name);
    return '${visualStyle.label} · $colorText · $modeText';
  }

  AppThemeSettings copyWith({
    AppVisualStyle? visualStyle,
    ThemeMode? themeMode,
    MonetColorMode? colorMode,
    String? presetId,
    int? customColorValue,
  }) {
    return AppThemeSettings(
      visualStyle: visualStyle ?? this.visualStyle,
      themeMode: themeMode ?? this.themeMode,
      colorMode: colorMode ?? this.colorMode,
      presetId: presetId ?? this.presetId,
      customColorValue: customColorValue ?? this.customColorValue,
    );
  }

  Map<String, dynamic> toJson() => {
    'visualStyle': visualStyle.id,
    'themeMode': themeMode.name,
    'colorMode': colorMode.id,
    'presetId': presetId,
    'customColorValue': customColorValue,
  };

  factory AppThemeSettings.fromJson(Map<String, dynamic> json) {
    final modeStr = json['themeMode'] as String?;
    final themeMode = switch (modeStr) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return AppThemeSettings(
      visualStyle: AppVisualStyle.fromId(json['visualStyle'] as String?),
      themeMode: themeMode,
      colorMode: MonetColorMode.fromId(json['colorMode'] as String?),
      presetId: (json['presetId'] as String?) ?? 'wusong',
      customColorValue: (json['customColorValue'] as num?)?.toInt() ?? 0xFF607D71,
    );
  }
}

/// Visual tokens attached to [ThemeData] so every page adapts seamlessly
/// across all 3 visual styles (Paper / Minimal / Ambient) and Light/Dark modes.
class AppThemeTokens extends ThemeExtension<AppThemeTokens> {
  const AppThemeTokens({
    required this.visualStyle,
    required this.pageBackground,
    required this.cardSurface,
    required this.cardBorderColor,
    required this.showCardBorder,
    required this.cardRadius,
    required this.cardShadowColor,
    required this.cardShadowBlur,
    required this.coverShadowColor,
    required this.heroGlowStart,
    required this.heroGlowMid,
    required this.navSurface,
    required this.navBorderColor,
    required this.gridLineColor,
    required this.monetSwatches,
  });

  final AppVisualStyle visualStyle;
  final Color pageBackground;
  final Color cardSurface;
  final Color cardBorderColor;
  final bool showCardBorder;
  final double cardRadius;
  final Color cardShadowColor;
  final double cardShadowBlur;
  final Color coverShadowColor;
  final Color heroGlowStart;
  final Color heroGlowMid;
  final Color navSurface;
  final Color navBorderColor;
  final Color gridLineColor;
  final List<Color> monetSwatches;

  static AppThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<AppThemeTokens>() ??
        AppThemeController.buildTokens(
          AppThemeController.current,
          Theme.of(context).brightness,
          Theme.of(context).colorScheme,
        );
  }

  @override
  AppThemeTokens copyWith({
    AppVisualStyle? visualStyle,
    Color? pageBackground,
    Color? cardSurface,
    Color? cardBorderColor,
    bool? showCardBorder,
    double? cardRadius,
    Color? cardShadowColor,
    double? cardShadowBlur,
    Color? coverShadowColor,
    Color? heroGlowStart,
    Color? heroGlowMid,
    Color? navSurface,
    Color? navBorderColor,
    Color? gridLineColor,
    List<Color>? monetSwatches,
  }) {
    return AppThemeTokens(
      visualStyle: visualStyle ?? this.visualStyle,
      pageBackground: pageBackground ?? this.pageBackground,
      cardSurface: cardSurface ?? this.cardSurface,
      cardBorderColor: cardBorderColor ?? this.cardBorderColor,
      showCardBorder: showCardBorder ?? this.showCardBorder,
      cardRadius: cardRadius ?? this.cardRadius,
      cardShadowColor: cardShadowColor ?? this.cardShadowColor,
      cardShadowBlur: cardShadowBlur ?? this.cardShadowBlur,
      coverShadowColor: coverShadowColor ?? this.coverShadowColor,
      heroGlowStart: heroGlowStart ?? this.heroGlowStart,
      heroGlowMid: heroGlowMid ?? this.heroGlowMid,
      navSurface: navSurface ?? this.navSurface,
      navBorderColor: navBorderColor ?? this.navBorderColor,
      gridLineColor: gridLineColor ?? this.gridLineColor,
      monetSwatches: monetSwatches ?? this.monetSwatches,
    );
  }

  @override
  AppThemeTokens lerp(ThemeExtension<AppThemeTokens>? other, double t) {
    if (other is! AppThemeTokens) return this;
    return AppThemeTokens(
      visualStyle: t < 0.5 ? visualStyle : other.visualStyle,
      pageBackground: Color.lerp(pageBackground, other.pageBackground, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      cardBorderColor: Color.lerp(cardBorderColor, other.cardBorderColor, t)!,
      showCardBorder: t < 0.5 ? showCardBorder : other.showCardBorder,
      cardRadius: cardRadius + (other.cardRadius - cardRadius) * t,
      cardShadowColor: Color.lerp(cardShadowColor, other.cardShadowColor, t)!,
      cardShadowBlur: cardShadowBlur + (other.cardShadowBlur - cardShadowBlur) * t,
      coverShadowColor: Color.lerp(coverShadowColor, other.coverShadowColor, t)!,
      heroGlowStart: Color.lerp(heroGlowStart, other.heroGlowStart, t)!,
      heroGlowMid: Color.lerp(heroGlowMid, other.heroGlowMid, t)!,
      navSurface: Color.lerp(navSurface, other.navSurface, t)!,
      navBorderColor: Color.lerp(navBorderColor, other.navBorderColor, t)!,
      gridLineColor: Color.lerp(gridLineColor, other.gridLineColor, t)!,
      monetSwatches: t < 0.5 ? monetSwatches : other.monetSwatches,
    );
  }
}

class AppThemeController {
  static const String settingKey = 'app.theme_settings_v1';

  static final ValueNotifier<AppThemeSettings> notifier =
      ValueNotifier<AppThemeSettings>(const AppThemeSettings());

  static AppThemeSettings get current => notifier.value;

  static Future<AppThemeSettings> load(AppDatabase db) async {
    final raw = await db.getSetting(settingKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        notifier.value = AppThemeSettings.fromJson(decoded);
      } catch (_) {}
    }
    return notifier.value;
  }

  static Future<void> update(AppDatabase db, AppThemeSettings next) async {
    notifier.value = next;
    await db.setSetting(settingKey, jsonEncode(next.toJson()));
  }

  static AppThemeTokens buildTokens(
    AppThemeSettings settings,
    Brightness brightness,
    ColorScheme scheme,
  ) {
    final isDark = brightness == Brightness.dark;
    final isCustomMonet = settings.colorMode == MonetColorMode.custom;

    Color tintSurface(Color base, double amount) {
      if (!isCustomMonet) return base;
      return Color.lerp(base, scheme.primary, amount) ?? base;
    }

    final swatches = <Color>[
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      scheme.primaryContainer,
      scheme.surfaceContainerHighest,
    ];

    switch (settings.visualStyle) {
      case AppVisualStyle.paper:
        final bg = isDark
            ? tintSurface(const Color(0xFF161513), 0.04)
            : tintSurface(const Color(0xFFF5F0E6), 0.045);
        final card = isDark
            ? tintSurface(const Color(0xFF211F1C), 0.05)
            : tintSurface(const Color(0xFFFFFDF8), 0.02);
        final border = isDark
            ? tintSurface(const Color(0xFF332F29), 0.12)
            : tintSurface(const Color(0xFFE5DCCB), 0.14);
        return AppThemeTokens(
          visualStyle: AppVisualStyle.paper,
          pageBackground: bg,
          cardSurface: card,
          cardBorderColor: border,
          showCardBorder: true,
          cardRadius: 18,
          cardShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.34)
              : const Color(0xFF4A3A24).withValues(alpha: 0.07),
          cardShadowBlur: 18,
          coverShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.50)
              : const Color(0xFF382A18).withValues(alpha: 0.18),
          heroGlowStart: scheme.primary.withValues(alpha: isDark ? 0.14 : 0.09),
          heroGlowMid: bg.withValues(alpha: 0.0),
          navSurface: card,
          navBorderColor: border,
          gridLineColor: scheme.onSurface.withValues(alpha: isDark ? 0.035 : 0.038),
          monetSwatches: swatches,
        );

      case AppVisualStyle.minimal:
        final bg = isDark
            ? tintSurface(const Color(0xFF0E1013), 0.035)
            : tintSurface(const Color(0xFFF8F9FB), 0.03);
        final card = isDark
            ? tintSurface(const Color(0xFF171A1F), 0.04)
            : const Color(0xFFFFFFFF);
        final border = isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06);
        return AppThemeTokens(
          visualStyle: AppVisualStyle.minimal,
          pageBackground: bg,
          cardSurface: card,
          cardBorderColor: border,
          showCardBorder: false,
          cardRadius: 16,
          cardShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.40)
              : const Color(0xFF0F172A).withValues(alpha: 0.05),
          cardShadowBlur: 16,
          coverShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.52)
              : const Color(0xFF0F172A).withValues(alpha: 0.14),
          heroGlowStart: scheme.primary.withValues(alpha: isDark ? 0.08 : 0.045),
          heroGlowMid: bg.withValues(alpha: 0.0),
          navSurface: card,
          navBorderColor: border,
          gridLineColor: scheme.onSurface.withValues(alpha: isDark ? 0.025 : 0.026),
          monetSwatches: swatches,
        );

      case AppVisualStyle.ambient:
        final bg = isDark
            ? tintSurface(const Color(0xFF111018), 0.06)
            : tintSurface(const Color(0xFFF4F3FA), 0.055);
        final card = isDark
            ? tintSurface(const Color(0xFF1D1B2A), 0.07)
            : tintSurface(const Color(0xFFFFFFFF), 0.025);
        final border = scheme.primary.withValues(alpha: isDark ? 0.22 : 0.14);
        return AppThemeTokens(
          visualStyle: AppVisualStyle.ambient,
          pageBackground: bg,
          cardSurface: card,
          cardBorderColor: border,
          showCardBorder: true,
          cardRadius: 22,
          cardShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.44)
              : scheme.primary.withValues(alpha: 0.10),
          cardShadowBlur: 24,
          coverShadowColor: isDark
              ? Colors.black.withValues(alpha: 0.55)
              : scheme.primary.withValues(alpha: 0.24),
          heroGlowStart: scheme.primary.withValues(alpha: isDark ? 0.34 : 0.22),
          heroGlowMid: scheme.tertiary.withValues(alpha: isDark ? 0.16 : 0.12),
          navSurface: card,
          navBorderColor: border,
          gridLineColor: scheme.primary.withValues(alpha: isDark ? 0.05 : 0.045),
          monetSwatches: swatches,
        );
    }
  }

  static ThemeData buildTheme(AppThemeSettings settings, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final seed = settings.effectiveSeedColor;

    final rawScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    final tokens = buildTokens(settings, brightness, rawScheme);

    final scheme = rawScheme.copyWith(
      surface: tokens.pageBackground,
      surfaceContainerLowest: tokens.cardSurface,
      surfaceContainerLow: tokens.cardSurface,
      surfaceContainer: tokens.cardSurface,
      outlineVariant: tokens.cardBorderColor,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: tokens.pageBackground,
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.pageBackground,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: tokens.cardSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          side: tokens.showCardBorder
              ? BorderSide(color: tokens.cardBorderColor)
              : BorderSide.none,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(color: tokens.cardBorderColor),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.cardBorderColor,
        thickness: 0.8,
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: scheme.primary.withValues(alpha: isDark ? 0.24 : 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
      ),
      extensions: [tokens],
    );
  }
}
