import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'format.dart';

/// RTT over time. Lines coloured by quality, failed probes as black ticks at
/// the top, network type as a coloured band at the bottom.
class RttChart extends StatelessWidget {
  final List<Sample> samples;

  /// Right edge of the time axis (now, for a live session).
  final int? endTs;
  final double height;

  const RttChart({super.key, required this.samples, this.endTs, this.height = 220});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _RttPainter(
              samples: samples,
              endTs: endTs,
              gridColor: scheme.outlineVariant,
              textColor: scheme.onSurfaceVariant,
              downColor: scheme.brightness == Brightness.dark
                  ? Colors.white
                  : qualityColors[Quality.down]!,
            ),
          ),
        ),
        const SizedBox(height: 6),
        _NetLegend(samples: samples),
      ],
    );
  }
}

class _NetLegend extends StatelessWidget {
  final List<Sample> samples;
  const _NetLegend({required this.samples});

  @override
  Widget build(BuildContext context) {
    final types = samples.map((s) => s.netType).toSet().toList()..sort();
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final t in types)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, color: netTypeColor(t)),
            const SizedBox(width: 4),
            Text(t, style: Theme.of(context).textTheme.labelSmall),
          ]),
      ],
    );
  }
}

class _RttPainter extends CustomPainter {
  final List<Sample> samples;
  final int? endTs;
  final Color gridColor;
  final Color textColor;
  final Color downColor;

  _RttPainter({
    required this.samples,
    required this.endTs,
    required this.gridColor,
    required this.textColor,
    required this.downColor,
  });

  static const double _left = 44;
  static const double _right = 8;
  static const double _top = 10;
  static const double _bandH = 10;
  static const double _axisH = 16;

  @override
  void paint(Canvas canvas, Size size) {
    final plotBottom = size.height - _bandH - _axisH - 4;
    final plotH = plotBottom - _top;
    final plotW = size.width - _left - _right;
    if (plotW <= 0 || plotH <= 0) return;

    if (samples.isEmpty) {
      _text(canvas, 'In attesa del primo campione…', Offset(_left, _top + plotH / 2));
      return;
    }

    final t0 = samples.first.ts;
    final t1 = math.max(endTs ?? samples.last.ts, t0 + 60 * 1000);
    double x(int ts) => _left + (ts - t0) / (t1 - t0) * plotW;

    // y scale: at least up to the "medium" threshold, at most 3000 ms.
    final rtts = samples.where((s) => s.rttMs != null).map((s) => s.rttMs!).toList()..sort();
    final p95 = percentile(rtts, 0.95) ?? 0;
    final yMax = (math.max(mediumMaxMs * 1.2, p95 * 1.15)).clamp(200.0, 3000.0);
    double y(int ms) => plotBottom - (math.min(ms, yMax) / yMax) * plotH;

    // grid / threshold lines
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final v in [goodMaxMs, mediumMaxMs, if (yMax > 1000) 1000, if (yMax > 2000) 2000]) {
      if (v > yMax) continue;
      final yy = y(v);
      _dashed(canvas, Offset(_left, yy), Offset(_left + plotW, yy), grid);
      _text(canvas, '$v', Offset(2, yy - 7));
    }
    canvas.drawLine(Offset(_left, plotBottom), Offset(_left + plotW, plotBottom), grid);
    _text(canvas, 'ms', const Offset(2, _top - 8));

    // RTT polyline segments coloured by quality of the later point
    final line = Paint()
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..style = PaintingStyle.fill;
    final down = Paint()
      ..color = downColor
      ..strokeWidth = 2;
    Sample? prev;
    for (final s in samples) {
      if (s.ok && s.rttMs != null) {
        final p = Offset(x(s.ts), y(s.rttMs!));
        line.color = qualityColors[s.quality]!;
        if (prev != null && prev.ok && prev.rttMs != null) {
          canvas.drawLine(Offset(x(prev.ts), y(prev.rttMs!)), p, line);
        }
        dot.color = line.color;
        canvas.drawCircle(p, 1.8, dot);
      } else {
        final xx = x(s.ts);
        canvas.drawLine(Offset(xx, _top), Offset(xx, _top + 10), down);
      }
      prev = s;
    }

    // network type band
    final bandTop = plotBottom + 4;
    final band = Paint();
    for (var i = 0; i < samples.length; i++) {
      final a = x(samples[i].ts);
      final b = i + 1 < samples.length ? x(samples[i + 1].ts) : math.min(a + 2, _left + plotW);
      band.color = netTypeColor(samples[i].netType);
      canvas.drawRect(Rect.fromLTRB(a, bandTop, math.max(b, a + 1), bandTop + _bandH), band);
    }

    // time axis labels
    final labelY = bandTop + _bandH + 2;
    for (var k = 0; k <= 3; k++) {
      final ts = t0 + ((t1 - t0) * k / 3).round();
      final xx = _left + plotW * k / 3;
      final dx = k == 0 ? 0.0 : (k == 3 ? -32.0 : -16.0);
      _text(canvas, fmtHm(ts), Offset(xx + dx, labelY));
    }
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    const dash = 4.0, gap = 4.0;
    var xx = a.dx;
    while (xx < b.dx) {
      c.drawLine(Offset(xx, a.dy), Offset(math.min(xx + dash, b.dx), a.dy), p);
      xx += dash + gap;
    }
  }

  void _text(Canvas c, String s, Offset at) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: textColor, fontSize: 10)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, at);
  }

  @override
  bool shouldRepaint(covariant _RttPainter old) =>
      old.samples != samples || old.endTs != endTs || old.gridColor != gridColor;
}
