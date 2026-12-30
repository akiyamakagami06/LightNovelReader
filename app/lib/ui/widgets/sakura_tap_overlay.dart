import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/haptics_service.dart';

/// Lightweight vector cherry-blossom (sakura) tap effect overlay.
/// - Listens transparently to pointer downs without ever blocking taps/scrolls.
/// - Spawns 5–7 delicate notched sakura petals that drift, sway, flutter in 3D,
///   and fade out over ~1.3s.
/// - Automatically suspends while inside [ReaderPage] (via [enterReader]/[exitReader])
///   and respects `sakuraTapEffect`, `reduceMotion`, and `lowPerformanceMode`.
/// - Consumes 0% CPU when idle (ticker only runs while petals are alive).
class SakuraTapOverlay extends StatefulWidget {
  const SakuraTapOverlay({super.key, required this.child});

  final Widget child;

  static int _readerDepth = 0;

  static bool get isSuppressedInReader => _readerDepth > 0;

  static void enterReader() {
    _readerDepth++;
  }

  static void exitReader() {
    if (_readerDepth > 0) _readerDepth--;
  }

  @override
  State<SakuraTapOverlay> createState() => _SakuraTapOverlayState();
}

class _SakuraTapOverlayState extends State<SakuraTapOverlay>
    with SingleTickerProviderStateMixin {
  static const int _maxPetals = 42;
  final List<_SakuraPetal> _petals = <_SakuraPetal>[];
  final math.Random _rng = math.Random();
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastTick = elapsed;

    for (var i = _petals.length - 1; i >= 0; i--) {
      final p = _petals[i];
      p.age += dt;
      if (p.age >= p.lifetime) {
        _petals.removeAt(i);
        continue;
      }
      // Gentle gravity + sinusoidal breeze sway
      p.vy += p.gravity * dt;
      p.x += (p.vx + math.sin(p.age * p.swayFreq + p.phase) * p.swayAmp) * dt;
      p.y += p.vy * dt;
      p.rotation += p.spinSpeed * dt;
      p.tilt += p.tiltSpeed * dt;
    }

    if (_petals.isEmpty) {
      _ticker.stop();
      _lastTick = Duration.zero;
    }
    if (mounted) setState(() {});
  }

  void _spawnAt(Offset position) {
    final fx = AppHaptics.current;
    if (!fx.sakuraTapEffect ||
        fx.reduceMotion ||
        fx.lowPerformanceMode ||
        SakuraTapOverlay.isSuppressedInReader) {
      return;
    }

    final count = 5 + _rng.nextInt(3); // 5..7 petals per tap
    for (var i = 0; i < count; i++) {
      if (_petals.length >= _maxPetals) {
        _petals.removeAt(0);
      }
      final angle = -math.pi * (0.15 + _rng.nextDouble() * 0.70);
      final speed = 18.0 + _rng.nextDouble() * 34.0;
      _petals.add(
        _SakuraPetal(
          x: position.dx + (_rng.nextDouble() - 0.5) * 14,
          y: position.dy + (_rng.nextDouble() - 0.5) * 10,
          vx: math.cos(angle) * speed * (_rng.nextBool() ? 1 : -1) * 0.75,
          vy: -14.0 - _rng.nextDouble() * 24.0,
          gravity: 58.0 + _rng.nextDouble() * 36.0,
          swayAmp: 16.0 + _rng.nextDouble() * 22.0,
          swayFreq: 3.2 + _rng.nextDouble() * 2.4,
          phase: _rng.nextDouble() * math.pi * 2,
          size: 7.5 + _rng.nextDouble() * 5.0,
          rotation: _rng.nextDouble() * math.pi * 2,
          spinSpeed: (_rng.nextDouble() - 0.5) * 3.8,
          tilt: _rng.nextDouble() * math.pi,
          tiltSpeed: 2.6 + _rng.nextDouble() * 2.8,
          lifetime: 1.15 + _rng.nextDouble() * 0.55,
          tintVariant: _rng.nextInt(3),
        ),
      );
    }

    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _spawnAt(event.position),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_petals.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _SakuraPainter(petals: _petals, isDark: isDark),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SakuraPetal {
  _SakuraPetal({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.size,
    required this.rotation,
    required this.spinSpeed,
    required this.tilt,
    required this.tiltSpeed,
    required this.lifetime,
    required this.tintVariant,
  });

  double x;
  double y;
  double vx;
  double vy;
  final double gravity;
  final double swayAmp;
  final double swayFreq;
  final double phase;
  final double size;
  double rotation;
  final double spinSpeed;
  double tilt;
  final double tiltSpeed;
  final double lifetime;
  final int tintVariant;
  double age = 0;
}

class _SakuraPainter extends CustomPainter {
  const _SakuraPainter({required this.petals, required this.isDark});

  final List<_SakuraPetal> petals;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in petals) {
      final t = (p.age / p.lifetime).clamp(0.0, 1.0);
      // Smooth fade-in (first 12%) and fade-out (last 40%)
      final alpha = t < 0.12
          ? (t / 0.12)
          : (t > 0.60 ? (1.0 - (t - 0.60) / 0.40) : 1.0);
      final effectiveAlpha = (alpha * (isDark ? 0.78 : 0.88)).clamp(0.0, 1.0);
      if (effectiveAlpha <= 0.01) continue;

      final baseColor = switch (p.tintVariant) {
        0 => const Color(0xFFF7B2C4),
        1 => const Color(0xFFFFCFD9),
        _ => const Color(0xFFF29CB3),
      };
      final tipColor = isDark
          ? const Color(0xFFFFE5EC)
          : const Color(0xFFFFF2F6);

      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.rotation);
      // 3D flutter foreshortening
      final flutterY = 0.42 + 0.58 * math.cos(p.tilt).abs();
      canvas.scale(1.0, flutterY);

      final s = p.size;
      // Classic notched cherry-blossom petal path
      final path = Path()
        ..moveTo(0, s * 0.85)
        ..cubicTo(-s * 0.85, s * 0.35, -s * 0.80, -s * 0.65, -s * 0.22, -s * 0.85)
        ..lineTo(0, -s * 0.52)
        ..lineTo(s * 0.22, -s * 0.85)
        ..cubicTo(s * 0.80, -s * 0.65, s * 0.85, s * 0.35, 0, s * 0.85)
        ..close();

      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            baseColor.withValues(alpha: effectiveAlpha),
            tipColor.withValues(alpha: effectiveAlpha),
          ],
        ).createShader(Rect.fromLTWH(-s, -s, s * 2, s * 2));

      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SakuraPainter oldDelegate) => true;
}
