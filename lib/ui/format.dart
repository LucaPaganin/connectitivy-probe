import 'package:flutter/material.dart';

import '../data/models.dart';
import 'theme.dart';

const qualityColors = {
  Quality.good: P.mare,
  Quality.medium: P.ginestra,
  Quality.poor: P.corallo,
  Quality.down: P.tunnel,
};

const qualityLabels = {
  Quality.good: 'Buona',
  Quality.medium: 'Lenta',
  Quality.poor: 'Pessima',
  Quality.down: 'Assente',
};

/// Muted hues, distinct from the quality colours.
Color netTypeColor(String t) => switch (t) {
      'WIFI' => const Color(0xFF6C8EF5),
      '5G' => const Color(0xFFA98BF0),
      '4G' => const Color(0xFF4F9FC4),
      '3G' => const Color(0xFFC99A6B),
      '2G' => const Color(0xFFC27A8E),
      'CELL' => const Color(0xFF7F8FA6),
      'NONE' => const Color(0xFF34445E),
      _ => const Color(0xFF7F8FA6),
    };

String netTypeLabel(String t) => switch (t) {
      'WIFI' => 'Wi‑Fi',
      'NONE' => 'Nessuna rete',
      'CELL' => 'Cellulare',
      'OTHER' => 'Altro',
      _ => t,
    };

String _two(int n) => n.toString().padLeft(2, '0');

const _days = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
const _months = ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic'];

String fmtTime(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

String fmtHm(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_two(d.hour)}:${_two(d.minute)}';
}

/// "mer 3 dic"
String fmtDay(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

String fmtDateTime(int ts) => '${fmtDay(ts)}, ${fmtHm(ts)}';

String fmtDuration(Duration d) {
  if (d.inHours > 0) return '${d.inHours} h ${_two(d.inMinutes % 60)} min';
  if (d.inMinutes > 0) return '${d.inMinutes} min';
  return '${d.inSeconds} s';
}

/// "01:42:13" for the live clock.
String fmtClock(Duration d) =>
    '${_two(d.inHours)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';

String fmtMs(int? ms) => ms == null ? '–' : '$ms ms';

String fmtPct(double x) => '${(x * 100).round()}%';
