import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart' hide Clip;

import '../models/project_models.dart';
import '../theme/studio_theme.dart';

class ProBadge extends StatelessWidget {
  const ProBadge({super.key, this.label = 'PRO'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: StudioColors.proGold.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: StudioColors.proGold.withValues(alpha: 0.7)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: StudioColors.proGold,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class LevelMeterWidget extends StatelessWidget {
  const LevelMeterWidget({
    super.key,
    required this.level,
    this.height = 18,
    this.label = 'Input level meter',
  });

  final double level;
  final double height;
  final String label;

  @override
  Widget build(BuildContext context) {
    final clamped = level.clamp(0.0, 1.0);
    return Semantics(
      label: '$label ${(clamped * 100).round()} percent',
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: StudioColors.bg,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: StudioColors.border),
        ),
        clipBehavior: ui.Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 60),
                  width: constraints.maxWidth * clamped,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        StudioColors.success,
                        StudioColors.warning,
                        StudioColors.danger,
                      ],
                      stops: [0.0, 0.72, 0.95],
                    ),
                  ),
                ),
                // Peak tick lines
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(
                    12,
                    (_) => Container(
                      width: 1,
                      color: StudioColors.bg.withValues(alpha: 0.55),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class TimelineRulerWidget extends StatelessWidget {
  const TimelineRulerWidget({
    super.key,
    required this.totalMs,
    required this.pixelsPerSecond,
    required this.playheadMs,
    required this.selectionStartMs,
    required this.selectionEndMs,
    required this.loopEnabled,
    required this.onSeek,
  });

  final int totalMs;
  final double pixelsPerSecond;
  final int playheadMs;
  final int selectionStartMs;
  final int selectionEndMs;
  final bool loopEnabled;
  final ValueChanged<int> onSeek;

  @override
  Widget build(BuildContext context) {
    final width = math.max(400.0, (totalMs / 1000.0) * pixelsPerSecond + 200);
    return Semantics(
      label: 'Timeline ruler. Playhead at ${formatTimeMs(playheadMs)}. Tap or drag to seek.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) {
          final ms = ((d.localPosition.dx / pixelsPerSecond) * 1000).round();
          onSeek((ms ~/ 10) * 10);
        },
        onHorizontalDragUpdate: (d) {
          final ms = ((d.localPosition.dx / pixelsPerSecond) * 1000).round();
          onSeek((ms ~/ 10) * 10);
        },
        child: SizedBox(
          width: width,
          height: 36,
          child: CustomPaint(
            painter: _RulerPainter(
              totalMs: totalMs,
              pixelsPerSecond: pixelsPerSecond,
              playheadMs: playheadMs,
              selectionStartMs: selectionStartMs,
              selectionEndMs: selectionEndMs,
              loopEnabled: loopEnabled,
            ),
          ),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.totalMs,
    required this.pixelsPerSecond,
    required this.playheadMs,
    required this.selectionStartMs,
    required this.selectionEndMs,
    required this.loopEnabled,
  });

  final int totalMs;
  final double pixelsPerSecond;
  final int playheadMs;
  final int selectionStartMs;
  final int selectionEndMs;
  final bool loopEnabled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = StudioColors.surfaceElevated,
    );

    if (loopEnabled && selectionEndMs > selectionStartMs) {
      final lx = (selectionStartMs / 1000.0) * pixelsPerSecond;
      final rx = (selectionEndMs / 1000.0) * pixelsPerSecond;
      canvas.drawRect(
        Rect.fromLTRB(lx, 0, rx, size.height),
        Paint()..color = StudioColors.accent.withValues(alpha: 0.22),
      );
    }

    final tickPaint = Paint()
      ..color = StudioColors.textSecondary.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final subTickPaint = Paint()
      ..color = StudioColors.border
      ..strokeWidth = 1;

    final totalSec = (size.width / pixelsPerSecond).ceil();
    final stepSec = pixelsPerSecond < 36 ? 2 : 1;

    for (var s = 0; s <= totalSec; s += stepSec) {
      final x = s * pixelsPerSecond;
      canvas.drawLine(Offset(x, size.height - 14), Offset(x, size.height), tickPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
          style: const TextStyle(color: StudioColors.textSecondary, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 3, 4));

      if (pixelsPerSecond >= 50) {
        final midX = x + pixelsPerSecond * 0.5;
        canvas.drawLine(
          Offset(midX, size.height - 7),
          Offset(midX, size.height),
          subTickPaint,
        );
      }
    }

    // Playhead triangle
    final px = (playheadMs / 1000.0) * pixelsPerSecond;
    final path = Path()
      ..moveTo(px - 6, 0)
      ..lineTo(px + 6, 0)
      ..lineTo(px, 11)
      ..close();
    canvas.drawPath(path, Paint()..color = StudioColors.accent);
    canvas.drawLine(
      Offset(px, 11),
      Offset(px, size.height),
      Paint()
        ..color = StudioColors.accent
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) =>
      old.playheadMs != playheadMs ||
      old.pixelsPerSecond != pixelsPerSecond ||
      old.selectionStartMs != selectionStartMs ||
      old.selectionEndMs != selectionEndMs ||
      old.loopEnabled != loopEnabled;
}

class WaveformClipWidget extends StatelessWidget {
  const WaveformClipWidget({
    super.key,
    required this.clip,
    required this.source,
    required this.trackColor,
    required this.pixelsPerSecond,
    required this.isSelected,
    required this.onTap,
    required this.onMoveDeltaMs,
    required this.onFadeInChanged,
    required this.onFadeOutChanged,
  });

  final Clip clip;
  final SourceFile? source;
  final Color trackColor;
  final double pixelsPerSecond;
  final bool isSelected;
  final VoidCallback onTap;
  final ValueChanged<int> onMoveDeltaMs;
  final ValueChanged<int> onFadeInChanged;
  final ValueChanged<int> onFadeOutChanged;

  @override
  Widget build(BuildContext context) {
    final width = math.max(36.0, (clip.durationMs / 1000.0) * pixelsPerSecond);
    return Semantics(
      label:
          'Clip ${clip.name}, starts at ${formatTimeMs(clip.timelineStartMs)}, duration ${formatTimeMs(clip.durationMs)}',
      selected: isSelected,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        onHorizontalDragEnd: (_) {},
        onHorizontalDragUpdate: (d) {
          final deltaMs = ((d.delta.dx / pixelsPerSecond) * 1000).round();
          if (deltaMs.abs() >= 10) onMoveDeltaMs(deltaMs);
        },
        child: Container(
          width: width,
          height: 62,
          decoration: BoxDecoration(
            color: trackColor.withValues(alpha: isSelected ? 0.28 : 0.16),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? Colors.white : trackColor.withValues(alpha: 0.7),
              width: isSelected ? 1.8 : 1.0,
            ),
          ),
          clipBehavior: ui.Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _WaveformPainter(
                    peaks: source?.peaks ?? const [],
                    sourceDurationMs: source?.durationMs ?? clip.durationMs,
                    sourceInMs: clip.sourceInMs,
                    sourceOutMs: clip.sourceOutMs,
                    fadeInMs: clip.fadeInMs,
                    fadeOutMs: clip.fadeOutMs,
                    fadeInCurve: clip.fadeInCurve,
                    fadeOutCurve: clip.fadeOutCurve,
                    color: trackColor,
                  ),
                ),
              ),
              Positioned(
                left: 6,
                top: 3,
                right: 6,
                child: Text(
                  clip.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              if (isSelected && width >= 64) ...[
                // Fade-in drag handle
                Positioned(
                  left: (clip.fadeInMs / 1000.0) * pixelsPerSecond,
                  top: 0,
                  child: GestureDetector(
                    onHorizontalDragUpdate: (d) {
                      final delta = ((d.delta.dx / pixelsPerSecond) * 1000).round();
                      onFadeInChanged((clip.fadeInMs + delta).clamp(0, clip.durationMs));
                    },
                    child: Semantics(
                      label: 'Fade in handle for ${clip.name}',
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
                // Fade-out drag handle
                Positioned(
                  right: (clip.fadeOutMs / 1000.0) * pixelsPerSecond,
                  top: 0,
                  child: GestureDetector(
                    onHorizontalDragUpdate: (d) {
                      final delta = ((-d.delta.dx / pixelsPerSecond) * 1000).round();
                      onFadeOutChanged((clip.fadeOutMs + delta).clamp(0, clip.durationMs));
                    },
                    child: Semantics(
                      label: 'Fade out handle for ${clip.name}',
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.peaks,
    required this.sourceDurationMs,
    required this.sourceInMs,
    required this.sourceOutMs,
    required this.fadeInMs,
    required this.fadeOutMs,
    required this.fadeInCurve,
    required this.fadeOutCurve,
    required this.color,
  });

  final List<double> peaks;
  final int sourceDurationMs;
  final int sourceInMs;
  final int sourceOutMs;
  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;
  final Color color;

  double _fadeGain(double t, FadeCurve curve) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return curve == FadeCurve.equalPower ? math.sin(t * math.pi / 2) : t;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.56;
    final maxAmp = size.height * 0.36;
    final barPaint = Paint()
      ..color = color.withValues(alpha: 0.92)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    final clipDur = math.max(1, sourceOutMs - sourceInMs);
    final count = math.max(12, (size.width / 3.0).floor());

    for (var i = 0; i < count; i++) {
      final frac = i / count;
      final x = frac * size.width;
      final relMs = frac * clipDur;
      final srcMs = sourceInMs + relMs;

      double amp;
      if (peaks.isNotEmpty && sourceDurationMs > 0) {
        final idx = ((srcMs / sourceDurationMs) * (peaks.length - 1))
            .round()
            .clamp(0, peaks.length - 1);
        amp = peaks[idx];
      } else {
        amp = (0.3 + 0.5 * math.sin(i * 0.45).abs());
      }

      if (fadeInMs > 0 && relMs < fadeInMs) {
        amp *= _fadeGain(relMs / fadeInMs, fadeInCurve);
      }
      final remMs = clipDur - relMs;
      if (fadeOutMs > 0 && remMs < fadeOutMs) {
        amp *= _fadeGain(remMs / fadeOutMs, fadeOutCurve);
      }

      final h = math.max(1.5, amp * maxAmp);
      canvas.drawLine(Offset(x, midY - h), Offset(x, midY + h), barPaint);
    }

    // Draw fade envelope overlays
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.78)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    if (fadeInMs > 0) {
      final fw = (fadeInMs / clipDur) * size.width;
      final path = Path()..moveTo(0, size.height);
      for (var step = 1; step <= 12; step++) {
        final t = step / 12.0;
        final g = _fadeGain(t, fadeInCurve);
        path.lineTo(fw * t, size.height * (1.0 - g));
      }
      canvas.drawPath(path, linePaint);
    }

    if (fadeOutMs > 0) {
      final fw = (fadeOutMs / clipDur) * size.width;
      final startX = size.width - fw;
      final path = Path()..moveTo(startX, 0);
      for (var step = 1; step <= 12; step++) {
        final t = step / 12.0;
        final g = _fadeGain(1.0 - t, fadeOutCurve);
        path.lineTo(startX + fw * t, size.height * (1.0 - g));
      }
      canvas.drawPath(path, linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) =>
      old.sourceInMs != sourceInMs ||
      old.sourceOutMs != sourceOutMs ||
      old.fadeInMs != fadeInMs ||
      old.fadeOutMs != fadeOutMs ||
      old.fadeInCurve != fadeInCurve ||
      old.fadeOutCurve != fadeOutCurve;
}

class NumericTimeEntryResult {
  NumericTimeEntryResult({
    required this.timelineStartMs,
    required this.sourceInMs,
    required this.sourceOutMs,
    required this.fadeInMs,
    required this.fadeOutMs,
    required this.fadeInCurve,
    required this.fadeOutCurve,
  });

  final int timelineStartMs;
  final int sourceInMs;
  final int sourceOutMs;
  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;
}

/// Accessible numeric time entry modal as an alternative to drag gestures (PRD).
Future<NumericTimeEntryResult?> showNumericTimeEntryDialog(
  BuildContext context, {
  required Clip clip,
}) {
  final startCtrl = TextEditingController(text: clip.timelineStartMs.toString());
  final inCtrl = TextEditingController(text: clip.sourceInMs.toString());
  final outCtrl = TextEditingController(text: clip.sourceOutMs.toString());
  final fadeInCtrl = TextEditingController(text: clip.fadeInMs.toString());
  final fadeOutCtrl = TextEditingController(text: clip.fadeOutMs.toString());
  var fadeInCurve = clip.fadeInCurve;
  var fadeOutCurve = clip.fadeOutCurve;

  return showDialog<NumericTimeEntryResult>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: StudioColors.surface,
        title: Text('Exact timing — ${clip.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter positions in milliseconds (snapped to 10 ms precision).',
                style: TextStyle(fontSize: 12, color: StudioColors.textSecondary),
              ),
              const SizedBox(height: 12),
              _numField('Timeline start (ms)', startCtrl),
              _numField('Source in (ms)', inCtrl),
              _numField('Source out (ms)', outCtrl),
              _numField('Fade in (ms)', fadeInCtrl),
              DropdownButtonFormField<FadeCurve>(
                initialValue: fadeInCurve,
                decoration: const InputDecoration(labelText: 'Fade in curve'),
                items: FadeCurve.values
                    .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                    .toList(),
                onChanged: (v) => setState(() => fadeInCurve = v ?? fadeInCurve),
              ),
              const SizedBox(height: 8),
              _numField('Fade out (ms)', fadeOutCtrl),
              DropdownButtonFormField<FadeCurve>(
                initialValue: fadeOutCurve,
                decoration: const InputDecoration(labelText: 'Fade out curve'),
                items: FadeCurve.values
                    .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                    .toList(),
                onChanged: (v) => setState(() => fadeOutCurve = v ?? fadeOutCurve),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              int parse(TextEditingController c, int fallback) =>
                  int.tryParse(c.text.trim()) ?? fallback;
              Navigator.pop(
                ctx,
                NumericTimeEntryResult(
                  timelineStartMs: parse(startCtrl, clip.timelineStartMs),
                  sourceInMs: parse(inCtrl, clip.sourceInMs),
                  sourceOutMs: parse(outCtrl, clip.sourceOutMs),
                  fadeInMs: parse(fadeInCtrl, clip.fadeInMs),
                  fadeOutMs: parse(fadeOutCtrl, clip.fadeOutMs),
                  fadeInCurve: fadeInCurve,
                  fadeOutCurve: fadeOutCurve,
                ),
              );
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
}

Widget _numField(String label, TextEditingController controller) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );
}
