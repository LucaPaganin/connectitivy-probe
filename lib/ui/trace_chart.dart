import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/models.dart';
import 'format.dart';
import 'theme.dart';

const _intervalMs = 5000;
const _yMaxMs = 1500;

/// RTT trace. Smooth monotone curve whose colour *is* the quality (vertical
/// gradient with hard stops at the thresholds); failed probes appear as
/// hatched "tunnels"; network type as a thin band underneath.
///
/// In [live] mode the time axis scrolls continuously (one frame at a time),
/// showing the last [window].
class TraceChart extends StatefulWidget {
  final List<Sample> samples;
  final bool live;
  final Duration window;
  final double height;

  const TraceChart({
    super.key,
    required this.samples,
    this.live = false,
    this.window = const Duration(minutes: 10),
    this.height = 240,
  });

  @override
  State<TraceChart> createState() => _TraceChartState();
}

class _TraceChartState extends State<TraceChart> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _clock = ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _clock.value = DateTime.now().millisecondsSinceEpoch);
    if (widget.live) _ticker.start();
  }

  @override
  void didUpdateWidget(TraceChart old) {
    super.didUpdateWidget(old);
    if (widget.live && !_ticker.isActive) _ticker.start();
    if (!widget.live && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Semantics(
      label: 'Grafico del tempo di risposta',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _TracePainter(
            samples: widget.samples,
            live: widget.live,
            window: widget.window,
            clock: _clock,
            pulse: widget.live && !reduceMotion,
            labelStyle: Theme.of(context).textTheme.labelSmall!.copyWith(color: P.nebbia),
          ),
        ),
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  final List<Sample> samples;
  final bool live;
  final Duration window;
  final ValueNotifier<int> clock;
  final bool pulse;
  final TextStyle labelStyle;

  _TracePainter({
    required this.samples,
    required this.live,
    required this.window,
    required this.clock,
    required this.pulse,
    required this.labelStyle,
  }) : super(repaint: live ? clock : null);

  static const _rightPad = 34.0;
  static const _topPad = 6.0;
  static const _bandH = 6.0;
  static const _bandGap = 10.0;
  static const _labelH = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
        0, _topPad, size.width - _rightPad, size.height - _bandH - _bandGap - _labelH);
    if (plot.width <= 0 || plot.height <= 0) return;

    // ---- axes ranges
    late int t0, t1;
    if (live) {
      t1 = clock.value;
      t0 = t1 - window.inMilliseconds;
    } else if (samples.isEmpty) {
      t1 = DateTime.now().millisecondsSinceEpoch;
      t0 = t1 - 60000;
    } else {
      t0 = samples.first.ts - _intervalMs ~/ 2;
      t1 = math.max(samples.last.ts + _intervalMs ~/ 2, t0 + 60000);
    }
    double x(num ts) => plot.left + (ts - t0) / (t1 - t0) * plot.width;
    double frac(num ms) => math.sqrt(math.min(ms, _yMaxMs) / _yMaxMs);
    double y(num ms) => plot.bottom - frac(ms) * plot.height;

    final visible = samples.where((s) => s.ts >= t0 - _intervalMs * 2).toList();

    // ---- threshold guides
    final guide = Paint()
      ..color = P.binario
      ..strokeWidth = 1;
    for (final v in const [goodMaxMs, mediumMaxMs, 1000]) {
      final yy = y(v);
      _dashed(canvas, Offset(plot.left, yy), Offset(plot.right, yy), guide);
      _label(canvas, '$v', Offset(plot.right + 6, yy - 7));
    }
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, guide);

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(plot.left, 0, plot.right, size.height));

    // ---- tunnels (runs of failed probes)
    final tunnelFill = Paint()..color = P.tunnel.withValues(alpha: 0.16);
    final hatch = Paint()
      ..color = P.tunnel.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    var i = 0;
    while (i < visible.length) {
      if (visible[i].ok) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 < visible.length && !visible[j + 1].ok) {
        j++;
      }
      final r = Rect.fromLTRB(
        x(visible[i].ts - _intervalMs / 2),
        plot.top,
        x(visible[j].ts + _intervalMs / 2),
        plot.bottom,
      );
      canvas.drawRect(r, tunnelFill);
      canvas.save();
      canvas.clipRect(r);
      for (var hx = r.left - r.height; hx < r.right; hx += 7) {
        canvas.drawLine(Offset(hx, r.bottom), Offset(hx + r.height, r.top), hatch);
      }
      canvas.restore();
      if (r.width > 70) _label(canvas, 'senza rete', Offset(r.left + 6, r.top + 4));
      i = j + 1;
    }

    // ---- curve
    final f150 = frac(goodMaxMs), f500 = frac(mediumMaxMs);
    final stops = [0.0, f150, f150, f500, f500, 1.0];
    final cols = [P.mare, P.mare, P.ginestra, P.ginestra, P.corallo, P.corallo];
    final from = Offset(0, plot.bottom), to = Offset(0, plot.top);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = ui.Gradient.linear(from, to, cols, stops);
    final fill = Paint()
      ..shader = ui.Gradient.linear(
          from, to, [for (final c in cols) c.withValues(alpha: 0.14)], stops);
    final dot = Paint()..shader = stroke.shader;

    for (final run in _okRuns(visible)) {
      final pts = [for (final s in run) Offset(x(s.ts), y(s.rttMs!))];
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, 2.5, dot);
        continue;
      }
      final path = _monotone(pts);
      final area = Path.from(path)
        ..lineTo(pts.last.dx, plot.bottom)
        ..lineTo(pts.first.dx, plot.bottom)
        ..close();
      canvas.drawPath(area, fill);
      canvas.drawPath(path, stroke);
    }

    // ---- network band
    final band = Paint();
    final bandTop = plot.bottom + _bandGap;
    for (final s in visible) {
      band.color = netTypeColor(s.netType);
      canvas.drawRect(
          Rect.fromLTRB(x(s.ts - _intervalMs / 2), bandTop, x(s.ts + _intervalMs / 2) + 0.5,
              bandTop + _bandH),
          band);
    }
    canvas.restore();

    // ---- live head
    if (live && visible.isNotEmpty && visible.last.ok) {
      final s = visible.last;
      final p = Offset(x(s.ts), y(s.rttMs!));
      final c = qualityColors[s.quality]!;
      if (pulse) {
        final phase = (clock.value % 1800) / 1800;
        canvas.drawCircle(p, 5 + 10 * phase,
            Paint()..color = c.withValues(alpha: 0.35 * (1 - phase)));
      }
      canvas.drawCircle(p, 6, Paint()..color = P.galleria);
      canvas.drawCircle(p, 4.2, Paint()..color = c);
    }

    // ---- time labels
    final ly = bandTop + _bandH + 4;
    if (live) {
      _label(canvas, '${window.inMinutes} min fa', Offset(plot.left, ly));
      _label(canvas, 'adesso', Offset(plot.right, ly), alignRight: true);
    } else {
      _label(canvas, fmtHm(t0), Offset(plot.left, ly));
      _label(canvas, fmtHm((t0 + t1) ~/ 2), Offset(plot.left + plot.width / 2 - 14, ly));
      _label(canvas, fmtHm(t1), Offset(plot.right, ly), alignRight: true);
    }

    if (visible.isEmpty) {
      _label(canvas, 'In attesa del primo campione',
          Offset(plot.left + plot.width / 2 - 80, plot.top + plot.height / 2 - 8));
    }
  }

  /// Consecutive successful probes, split where there is a gap in time.
  Iterable<List<Sample>> _okRuns(List<Sample> s) sync* {
    var cur = <Sample>[];
    for (final x in s) {
      final gap = cur.isNotEmpty && x.ts - cur.last.ts > _intervalMs * 3;
      if (!x.ok || x.rttMs == null || gap) {
        if (cur.isNotEmpty) yield cur;
        cur = <Sample>[];
        if (x.ok && x.rttMs != null) cur.add(x);
      } else {
        cur.add(x);
      }
    }
    if (cur.isNotEmpty) yield cur;
  }

  /// Monotone cubic interpolation (Fritsch–Carlson): smooth, no overshoot.
  Path _monotone(List<Offset> p) {
    final n = p.length;
    final dx = List<double>.generate(n - 1, (i) => p[i + 1].dx - p[i].dx);
    final s = List<double>.generate(
        n - 1, (i) => dx[i] == 0 ? 0 : (p[i + 1].dy - p[i].dy) / dx[i]);
    final m = List<double>.filled(n, 0);
    m[0] = s[0];
    m[n - 1] = s[n - 2];
    for (var i = 1; i < n - 1; i++) {
      m[i] = s[i - 1] * s[i] <= 0 ? 0 : (s[i - 1] + s[i]) / 2;
    }
    for (var i = 0; i < n - 1; i++) {
      if (s[i] == 0) {
        m[i] = 0;
        m[i + 1] = 0;
        continue;
      }
      final a = m[i] / s[i], b = m[i + 1] / s[i];
      final h = a * a + b * b;
      if (h > 9) {
        final t = 3 / math.sqrt(h);
        m[i] = t * a * s[i];
        m[i + 1] = t * b * s[i];
      }
    }
    final path = Path()..moveTo(p[0].dx, p[0].dy);
    for (var i = 0; i < n - 1; i++) {
      final h = dx[i] / 3;
      path.cubicTo(p[i].dx + h, p[i].dy + m[i] * h, p[i + 1].dx - h,
          p[i + 1].dy - m[i + 1] * h, p[i + 1].dx, p[i + 1].dy);
    }
    return path;
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    const dash = 3.0, gap = 5.0;
    for (var xx = a.dx; xx < b.dx; xx += dash + gap) {
      c.drawLine(Offset(xx, a.dy), Offset(math.min(xx + dash, b.dx), a.dy), p);
    }
  }

  void _label(Canvas c, String s, Offset at, {bool alignRight = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, alignRight ? at.translate(-tp.width, 0) : at);
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) =>
      old.samples != samples || old.live != live || old.pulse != pulse;
}

/// Whole-trip quality strip: one slice per probe, coloured by quality.
class TripStrip extends StatelessWidget {
  final List<Sample> samples;
  final double height;
  const TripStrip({super.key, required this.samples, this.height = 8});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _StripPainter(samples)),
      );
}

class _StripPainter extends CustomPainter {
  final List<Sample> samples;
  _StripPainter(this.samples);

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    canvas.clipRRect(rr);
    canvas.drawRect(Offset.zero & size, Paint()..color = P.binario);
    if (samples.isEmpty) return;
    final t0 = samples.first.ts;
    final t1 = math.max(samples.last.ts + _intervalMs, t0 + 1);
    double x(num ts) => (ts - t0) / (t1 - t0) * size.width;
    final p = Paint();
    for (final s in samples) {
      p.color = qualityColors[s.quality]!;
      canvas.drawRect(
          Rect.fromLTRB(x(s.ts), 0, x(s.ts + _intervalMs) + 0.5, size.height), p);
    }
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) => old.samples != samples;
}
