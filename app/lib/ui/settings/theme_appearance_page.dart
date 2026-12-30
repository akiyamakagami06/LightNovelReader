import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../theme/app_theme.dart';
import '../widgets/editorial_widgets.dart';
import 'haptics_service.dart';

/// Editorial "主题配色 / APPEARANCE / MONET" page:
/// - 01 / TONAL PALETTE: 原色 / 自选配色 + 浅色/暗夜/跟随系统 + live 5-swatch story card
/// - 02 / SOURCE COLOR: 6 Monet presets (雾松/浅海/鸢尾/胭脂/麦穗/石墨) + custom HSL picker
/// - 03 / VISUAL STYLE: 3 switchable UI themes (温润纸书 / 极简日系 / 封面氛围)
class ThemeAppearancePage extends StatefulWidget {
  const ThemeAppearancePage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<ThemeAppearancePage> createState() => _ThemeAppearancePageState();
}

class _ThemeAppearancePageState extends State<ThemeAppearancePage> {
  Future<void> _save(AppThemeSettings next) async {
    AppHaptics.button();
    await AppThemeController.update(widget.db, next);
  }

  Future<void> _openCustomColorPicker(AppThemeSettings current) async {
    var hsl = HSLColor.fromColor(current.effectiveSeedColor);
    final picked = await showDialog<Color>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final color = hsl.toColor();
            final hex =
                '#${(color.toARGB32() & 0x00FFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0')}';
            return AlertDialog(
              title: const Text('自选主色'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 64,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      hex,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: color.computeLuminance() > 0.45
                            ? Colors.black87
                            : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _HslSliderRow(
                    label: '色相',
                    value: hsl.hue,
                    min: 0,
                    max: 360,
                    onChanged: (v) =>
                        setDialogState(() => hsl = hsl.withHue(v)),
                  ),
                  _HslSliderRow(
                    label: '饱和度',
                    value: hsl.saturation,
                    min: 0.08,
                    max: 0.90,
                    onChanged: (v) =>
                        setDialogState(() => hsl = hsl.withSaturation(v)),
                  ),
                  _HslSliderRow(
                    label: '明度',
                    value: hsl.lightness,
                    min: 0.22,
                    max: 0.65,
                    onChanged: (v) =>
                        setDialogState(() => hsl = hsl.withLightness(v)),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, color),
                  child: const Text('应用此主色'),
                ),
              ],
            );
          },
        );
      },
    );

    if (picked != null) {
      await _save(
        current.copyWith(
          colorMode: MonetColorMode.custom,
          presetId: 'custom',
          customColorValue: picked.toARGB32(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemeSettings>(
      valueListenable: AppThemeController.notifier,
      builder: (context, settings, _) {
        final cs = Theme.of(context).colorScheme;
        final tokens = AppThemeTokens.of(context);

        return Scaffold(
          appBar: AppBar(
            leadingWidth: 64,
            leading: const Padding(
              padding: EdgeInsets.only(left: 12),
              child: EditorialBackButton(),
            ),
            centerTitle: true,
            title: Column(
              children: [
                const Text(
                  '主题配色',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                Text(
                  'APPEARANCE / MONET',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.5,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          body: EditorialGridBackground(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
              children: [
                // 01 / TONAL PALETTE
                const EditorialSectionHeader(
                  index: '01',
                  englishLabel: 'TONAL PALETTE',
                  title: '莫奈配色',
                  subtitle: '浅色与深色自动配套，阅读器保留独立护眼配色。',
                ),
                const SizedBox(height: 16),

                // Mode pills: 原色 / 自选配色
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final mode in MonetColorMode.values)
                      _SoftPillButton(
                        label: mode.label,
                        selected: settings.colorMode == mode,
                        onTap: () => _save(settings.copyWith(colorMode: mode)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Brightness pills: 跟随系统 / 浅色日间 / 暗夜护眼
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _SoftPillButton(
                      label: '跟随系统',
                      compact: true,
                      selected: settings.themeMode == ThemeMode.system,
                      onTap: () =>
                          _save(settings.copyWith(themeMode: ThemeMode.system)),
                    ),
                    _SoftPillButton(
                      label: '浅色日间',
                      compact: true,
                      selected: settings.themeMode == ThemeMode.light,
                      onTap: () =>
                          _save(settings.copyWith(themeMode: ThemeMode.light)),
                    ),
                    _SoftPillButton(
                      label: '暗夜护眼',
                      compact: true,
                      selected: settings.themeMode == ThemeMode.dark,
                      onTap: () =>
                          _save(settings.copyWith(themeMode: ThemeMode.dark)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Story preview card ("故事，自有它的颜色。")
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.cardBorderColor.withValues(alpha: 0.9),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: tokens.cardShadowColor,
                        blurRadius: tokens.cardShadowBlur,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '故事，自有它的颜色。',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '页面、玻璃与控件，温和地保持一致。',
                        style: TextStyle(
                          fontSize: 13,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          for (var i = 0; i < tokens.monetSwatches.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 260),
                                height: 32,
                                decoration: BoxDecoration(
                                  color: tokens.monetSwatches[i],
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                // 02 / SOURCE COLOR
                const SizedBox(height: 28),
                const EditorialSectionHeader(
                  index: '02',
                  englishLabel: 'SOURCE COLOR',
                  title: '选择主色',
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: MonetPreset.all.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 14,
                    childAspectRatio: 1.18,
                  ),
                  itemBuilder: (context, idx) {
                    final preset = MonetPreset.all[idx];
                    final selected =
                        settings.colorMode == MonetColorMode.custom &&
                        settings.presetId == preset.id;
                    return _PresetSwatchCard(
                      preset: preset,
                      selected: selected,
                      onTap: () => _save(
                        settings.copyWith(
                          colorMode: MonetColorMode.custom,
                          presetId: preset.id,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _ActionPillButton(
                        label: '自选颜色',
                        icon: Icons.palette_outlined,
                        onTap: () => _openCustomColorPicker(settings),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionPillButton(
                        label: '恢复原色',
                        icon: Icons.refresh_rounded,
                        onTap: () => _save(
                          settings.copyWith(colorMode: MonetColorMode.original),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '当前主色  ${settings.seedHex}',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.6,
                    color: cs.onSurfaceVariant,
                  ),
                ),

                // 03 / VISUAL STYLE (3 switchable layouts)
                const SizedBox(height: 30),
                const EditorialSectionHeader(
                  index: '03',
                  englishLabel: 'VISUAL STYLE',
                  title: '界面风格',
                  subtitle: '三套书架与页面气质随时自由切换，立即生效。',
                ),
                const SizedBox(height: 14),
                for (final style in AppVisualStyle.values) ...[
                  _VisualStyleCard(
                    style: style,
                    selected: settings.visualStyle == style,
                    onTap: () => _save(settings.copyWith(visualStyle: style)),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SoftPillButton extends StatelessWidget {
  const _SoftPillButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    return Material(
      color: selected
          ? cs.primary.withValues(alpha: 0.16)
          : tokens.cardSurface.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 18,
            vertical: compact ? 8 : 11,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? cs.primary.withValues(alpha: 0.35)
                  : tokens.cardBorderColor.withValues(alpha: 0.55),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: compact ? 12.5 : 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? cs.primary : cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetSwatchCard extends StatelessWidget {
  const _PresetSwatchCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final MonetPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: tokens.cardSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected
                      ? cs.primary
                      : tokens.cardBorderColor.withValues(alpha: 0.85),
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Row(
                  children: [
                    for (final c in preset.swatches)
                      Expanded(child: Container(color: c)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            preset.name,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? cs.primary : cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionPillButton extends StatelessWidget {
  const _ActionPillButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    return Material(
      color: tokens.cardSurface.withValues(alpha: 0.86),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: tokens.cardBorderColor.withValues(alpha: 0.8),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: cs.onSurface),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VisualStyleCard extends StatelessWidget {
  const _VisualStyleCard({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final AppVisualStyle style;
  final bool selected;
  final VoidCallback onTap;

  IconData get _icon => switch (style) {
    AppVisualStyle.paper => Icons.menu_book_rounded,
    AppVisualStyle.minimal => Icons.crop_portrait_rounded,
    AppVisualStyle.ambient => Icons.auto_awesome_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    return Material(
      color: tokens.cardSurface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? cs.primary
                  : tokens.cardBorderColor.withValues(alpha: 0.9),
              width: selected ? 1.8 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: tokens.cardShadowColor,
                blurRadius: selected ? 16 : 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected
                      ? cs.primary.withValues(alpha: 0.16)
                      : cs.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _icon,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          style.label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: selected ? cs.primary : cs.onSurface,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          style.englishTag,
                          style: TextStyle(
                            fontSize: 9.5,
                            letterSpacing: 1.1,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      style.description,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? cs.primary : cs.outlineVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HslSliderRow extends StatelessWidget {
  const _HslSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(label, style: const TextStyle(fontSize: 12.5)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
