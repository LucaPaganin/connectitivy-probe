import 'package:flutter/material.dart';

import '../data/models.dart';

const qualityColors = {
  Quality.good: Color(0xFF2E7D32),
  Quality.medium: Color(0xFFF9A825),
  Quality.poor: Color(0xFFD32F2F),
  Quality.down: Color(0xFF111111),
};

const qualityLabels = {
  Quality.good: 'Buona',
  Quality.medium: 'Media',
  Quality.poor: 'Scarsa',
  Quality.down: 'Assente',
};

Color netTypeColor(String t) => switch (t) {
      'WIFI' => const Color(0xFF1E88E5),
      '5G' => const Color(0xFF6A1B9A),
      '4G' => const Color(0xFF00897B),
      '3G' => const Color(0xFFFB8C00),
      '2G' => const Color(0xFFE53935),
      'CELL' => const Color(0xFF8D6E63),
      'NONE' => const Color(0xFF212121),
      _ => const Color(0xFF9E9E9E),
    };

String _two(int n) => n.toString().padLeft(2, '0');

String fmtTime(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

String fmtHm(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_two(d.hour)}:${_two(d.minute)}';
}

String fmtDateTime(int ts) {
  final d = DateTime.fromMillisecondsSinceEpoch(ts);
  return '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}';
}

String fmtDuration(Duration d) {
  if (d.inHours > 0) return '${d.inHours} h ${_two(d.inMinutes % 60)} min';
  if (d.inMinutes > 0) return '${d.inMinutes} min ${_two(d.inSeconds % 60)} s';
  return '${d.inSeconds} s';
}

String fmtMs(int? ms) => ms == null ? '–' : '$ms ms';

String fmtPct(double x) => '${(x * 100).toStringAsFixed(0)}%';
