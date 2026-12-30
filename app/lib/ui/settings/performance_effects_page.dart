import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../widgets/editorial_widgets.dart';
import 'haptics_service.dart';

/// Full "性能与动效" page: refresh-rate preference, low-performance mode,
/// live frosted-glass preview (blur & opacity), reduced motion, and haptics entry.
class PerformanceEffectsPage extends StatefulWidget {
  const PerformanceEffectsPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<PerformanceEffectsPage> createState() => _PerformanceEffectsPageState();
}

class _PerformanceEffectsPageState extends State<PerformanceEffectsPage> {
  HapticMotionSettings _cfg = const HapticMotionSettings();
  DisplayRefreshInfo _displayInfo = const DisplayRefreshInfo(
    currentHz: 60,
    maxHz: 60,
    requestedHz: 0,
  );
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppHaptics.load(widget.db);
    final info = await AppHaptics.getRefreshRateInfo();
    if (!mounted) return;
    setState(() {
      _cfg = AppHaptics.current;
      _displayInfo = info;
      _loading = false;
    });
  }

  Future<void> _save(HapticMotionSettings next) async {
    setState(() => _cfg = next);
    await AppHaptics.update(widget.db, next);
    final info = await AppHaptics.getRefreshRateInfo();
    if (mounted) setState(() => _displayInfo = info);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final effectiveBlur = _cfg.lowPerformanceMode ? 0.0 : _cfg.glassBlur;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const SerifPageTitle('性能与动效', fontSize: 20),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Text(
                  '显示流畅度',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.speed_rounded, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              '帧率偏好',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final mode in RefreshRatePreference.values)
                              ChoiceChip(
                                label: Text(mode.label),
                                selected: _cfg.refreshRate == mode,
                                onSelected: (_) {
                                  AppHaptics.button();
                                  _save(_cfg.copyWith(refreshRate: mode));
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '系统报告：${_displayInfo.currentHz.round()} Hz  ·  屏幕最高支持：${_displayInfo.maxHz.round()} Hz\n'
                          '高刷新率适合滚动与翻页，较低刷新率更省电；最终调度仍由手机系统决定。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.battery_saver_rounded),
                    title: const Text('低性能设备模式'),
                    subtitle: const Text('关闭玻璃实时模糊并简化阴影与动画，老机型更流畅省电'),
                    value: _cfg.lowPerformanceMode,
                    onChanged: (v) {
                      AppHaptics.button();
                      _save(
                        _cfg.copyWith(
                          lowPerformanceMode: v,
                          reduceMotion: v ? true : _cfg.reduceMotion,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '视觉效果 · 玻璃外观实时预览',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Live frosted-glass preview
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            height: 76,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Container(
                                  decoration: const BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Color(0xFFD88CA0),
                                        Color(0xFF4A8CC7),
                                        Color(0xFFD9A353),
                                        Color(0xFF2E7D73),
                                      ],
                                    ),
                                  ),
                                ),
                                Center(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(18),
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(
                                        sigmaX: effectiveBlur,
                                        sigmaY: effectiveBlur,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: cs.surface.withValues(
                                            alpha: _cfg.glassOpacity,
                                          ),
                                          borderRadius: BorderRadius.circular(18),
                                          border: Border.all(
                                            color: cs.outlineVariant.withValues(
                                              alpha: 0.45,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          _cfg.lowPerformanceMode
                                              ? '低性能模式已关闭模糊'
                                              : '底部导航栏玻璃实时预览',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('模糊度'),
                            Text(_cfg.glassBlur.toStringAsFixed(0)),
                          ],
                        ),
                        Slider(
                          min: 0,
                          max: 20,
                          divisions: 20,
                          value: _cfg.glassBlur,
                          onChanged: _cfg.lowPerformanceMode
                              ? null
                              : (v) {
                                  AppHaptics.sliderTick();
                                  _save(_cfg.copyWith(glassBlur: v));
                                },
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('不透明度'),
                            Text('${(_cfg.glassOpacity * 100).round()}%'),
                          ],
                        ),
                        Slider(
                          min: 0.5,
                          max: 1.0,
                          divisions: 25,
                          value: _cfg.glassOpacity,
                          onChanged: (v) {
                            AppHaptics.sliderTick();
                            _save(_cfg.copyWith(glassOpacity: v));
                          },
                        ),
                        const SizedBox(height: 6),
                        FilledButton.tonal(
                          onPressed: () {
                            AppHaptics.button();
                            _save(
                              _cfg.copyWith(
                                glassBlur: 8.0,
                                glassOpacity: 0.87,
                              ),
                            );
                          },
                          child: const Text('恢复默认'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '交互动效',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.local_florist_outlined),
                        title: const Text('点击落樱动效'),
                        subtitle: const Text(
                          '轻点界面时在指尖飘落樱花花瓣（看书正文时自动静默，不打扰阅读）',
                        ),
                        value: _cfg.sakuraTapEffect,
                        onChanged: _cfg.lowPerformanceMode || _cfg.reduceMotion
                            ? null
                            : (v) {
                                AppHaptics.button();
                                _save(_cfg.copyWith(sakuraTapEffect: v));
                              },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.motion_photos_off_outlined),
                        title: const Text('减少动态效果'),
                        subtitle: const Text('关闭翻页、落樱与书架切换动画，护眼省电'),
                        value: _cfg.reduceMotion,
                        onChanged: (v) {
                          AppHaptics.button();
                          _save(_cfg.copyWith(reduceMotion: v));
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '触感反馈',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.vibration_rounded),
                    title: const Text(
                      '振动反馈',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _cfg.enabled
                          ? '已开启 · 全部强度：${_cfg.strength.label}（7 项交互可独立调节）'
                          : '已关闭（保留各项细分设置）',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      AppHaptics.button();
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (context) => HapticSettingsPage(db: widget.db),
                        ),
                      );
                      await _load();
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class HapticSettingsPage extends StatefulWidget {
  const HapticSettingsPage({super.key, required this.db});

  final AppDatabase db;

  @override
  State<HapticSettingsPage> createState() => _HapticSettingsPageState();
}

class _HapticSettingsPageState extends State<HapticSettingsPage> {
  HapticMotionSettings _cfg = const HapticMotionSettings();
  bool _hasAmplitude = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppHaptics.load(widget.db);
    final amp = await AppHaptics.hasAmplitudeControl();
    if (!mounted) return;
    setState(() {
      _cfg = AppHaptics.current;
      _hasAmplitude = amp;
      _loading = false;
    });
  }

  Future<void> _save(HapticMotionSettings next) async {
    setState(() => _cfg = next);
    await AppHaptics.update(widget.db, next);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Column(
          children: [
            const Text(
              '振动反馈',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'SYSTEM / HAPTICS',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.4,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            '振动反馈',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text('关闭后保留各项设置'),
                          value: _cfg.enabled,
                          onChanged: (v) async {
                            await _save(_cfg.copyWith(enabled: v));
                            if (v) await AppHaptics.triggerStrength(_cfg.strength);
                          },
                        ),
                        const Divider(height: 16),
                        const Text('全部强度'),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final s in HapticStrength.values)
                              ChoiceChip(
                                label: Text(s.label),
                                selected: _cfg.strength == s,
                                onSelected: _cfg.enabled
                                    ? (_) async {
                                        final cleared = _cfg.copyWith(
                                          strength: s,
                                          categoryStrengths: const {},
                                        );
                                        await _save(cleared);
                                        await AppHaptics.triggerStrength(s);
                                      }
                                    : null,
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _hasAmplitude
                              ? '设备支持硬件振幅控制；实际强度仍受系统静音/震动设置影响。'
                              : '已通过原生马达 / 系统触感驱动；实际强度受系统设置和硬件调校影响。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '按交互调整',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < HapticCategory.values.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        _buildCategoryRow(HapticCategory.values[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildCategoryRow(HapticCategory cat) {
    final enabled = _cfg.enabled && _cfg.isCategoryEnabled(cat);
    final str = _cfg.strengthFor(cat);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cat.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      cat.subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Switch(
                value: _cfg.isCategoryEnabled(cat),
                onChanged: _cfg.enabled
                    ? (v) async {
                        await _save(_cfg.withCategoryEnabled(cat, v));
                        if (v) await AppHaptics.triggerStrength(str);
                      }
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final s in HapticStrength.values)
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(s.label),
                        selected: str == s,
                        onSelected: enabled
                            ? (_) async {
                                await _save(_cfg.withCategoryStrength(cat, s));
                                await AppHaptics.triggerStrength(s);
                              }
                            : null,
                      ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: enabled
                    ? () => AppHaptics.triggerStrength(str)
                    : null,
                child: const Text('试振'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
