import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'theme.dart';
import 'trace_chart.dart';

const _styleUrl = 'https://tiles.openfreemap.org/styles/fiord';

class ReportScreen extends StatefulWidget {
  final ProbeRepository repo;
  final int sessionId;
  const ReportScreen({super.key, required this.repo, required this.sessionId});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  Session? _session;
  List<Sample> _samples = const [];
  bool _loading = true;
  MapLibreMapController? _map;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await widget.repo.session(widget.sessionId);
    final samples = await widget.repo.samples(widget.sessionId);
    if (!mounted) return;
    setState(() {
      _session = s;
      _samples = samples;
      _loading = false;
    });
  }

  Future<void> _export() async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/viaggio_${widget.sessionId}.csv');
    await f.writeAsString(samplesToCsv(widget.sessionId, _samples));
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'text/csv')],
      subject: 'Viaggio del ${fmtDateTime(_session?.startedAt ?? _samples.first.ts)}',
    ));
  }

  // ---- map ---------------------------------------------------------------

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    final track = buildTrack(_samples);
    await map.addGeoJsonSource('track', {
      'type': 'FeatureCollection',
      'features': [
        for (final seg in track)
          {
            'type': 'Feature',
            'properties': {'color': _hex(qualityColors[seg.quality]!)},
            'geometry': {'type': 'LineString', 'coordinates': seg.coords},
          }
      ],
    });
    // dark casing under the coloured line, so it reads on any tile
    await map.addLineLayer(
      'track',
      'track-casing',
      const LineLayerProperties(
        lineColor: '#0F1A2B',
        lineWidth: 9,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );
    await map.addLineLayer(
      'track',
      'track-line',
      const LineLayerProperties(
        lineColor: ['get', 'color'],
        lineWidth: 5,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );

    final spots = findBlackSpots(_samples).where((b) => b.lat != null).toList();
    await map.addGeoJsonSource('spots', {
      'type': 'FeatureCollection',
      'features': [
        for (final b in spots)
          {
            'type': 'Feature',
            'properties': <String, Object>{},
            'geometry': {
              'type': 'Point',
              'coordinates': [b.lon, b.lat]
            },
          }
      ],
    });
    await map.addCircleLayer(
      'spots',
      'spots-circle',
      CircleLayerProperties(
        circleRadius: 8,
        circleColor: '#0F1A2B',
        circleStrokeColor: _hex(P.corallo),
        circleStrokeWidth: 3,
      ),
    );

    final bounds = _bounds();
    if (bounds != null) {
      await map.moveCamera(CameraUpdate.newLatLngBounds(bounds,
          left: 36, top: 36, right: 36, bottom: 36));
    }
  }

  LatLngBounds? _bounds() {
    final pts = _samples.where((s) => s.hasLocation).toList();
    if (pts.isEmpty) return null;
    var minLat = pts.first.lat!, maxLat = minLat;
    var minLon = pts.first.lon!, maxLon = minLon;
    for (final p in pts) {
      minLat = math.min(minLat, p.lat!);
      maxLat = math.max(maxLat, p.lat!);
      minLon = math.min(minLon, p.lon!);
      maxLon = math.max(maxLon, p.lon!);
    }
    const eps = 0.002;
    return LatLngBounds(
      southwest: LatLng(minLat - eps, minLon - eps),
      northeast: LatLng(maxLat + eps, maxLon + eps),
    );
  }

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  void _focus(BlackSpot b) {
    if (b.lat == null) return;
    _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(b.lat!, b.lon!), 14.5),
        duration: const Duration(milliseconds: 700));
  }

  // ---- UI ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold();
    final t = Theme.of(context).textTheme;
    final s = _session;
    final stats = SessionStats.of(_samples);
    final spots = findBlackSpots(_samples);
    final located = _samples.where((x) => x.hasLocation);
    final start = s?.startedAt ?? stats.firstTs ?? 0;
    final end = s?.endedAt ?? stats.lastTs ?? start;
    final muted = t.bodyMedium!.copyWith(color: P.nebbia);

    return Scaffold(
      appBar: AppBar(
        title: Text(fmtDay(start)),
        actions: [
          IconButton(
            tooltip: 'Esporta CSV',
            icon: const Icon(Icons.ios_share),
            onPressed: _samples.isEmpty ? null : _export,
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.38,
            child: located.isEmpty
                ? Center(child: Text('Nessuna posizione GPS in questo viaggio', style: muted))
                : MapLibreMap(
                    styleString: _styleUrl,
                    initialCameraPosition: CameraPosition(
                      target: LatLng(located.first.lat!, located.first.lon!),
                      zoom: 10,
                    ),
                    onMapCreated: (c) => _map = c,
                    onStyleLoadedCallback: _onStyleLoaded,
                  ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
              children: [
                Text('Dalle ${fmtHm(start)} alle ${fmtHm(end)}', style: t.headlineSmall),
                Text(fmtDuration(Duration(milliseconds: end - start)), style: muted),
                const SizedBox(height: 18),
                TripStrip(samples: _samples, height: 12),
                const SizedBox(height: 10),
                _QualityLegend(stats: stats),
                const SizedBox(height: 28),
                Row(children: [
                  _Figure(value: fmtMs(stats.medianRtt), label: 'risposta tipica'),
                  _Figure(value: fmtMs(stats.p90Rtt), label: 'nei momenti lenti'),
                ]),
                const SizedBox(height: 16),
                Row(children: [
                  _Figure(
                    value: fmtPct(stats.failRate),
                    label: 'controlli senza risposta',
                    color: stats.failed > 0 ? P.corallo : null,
                  ),
                  _Figure(value: '${stats.total}', label: 'controlli in tutto'),
                ]),
                const SizedBox(height: 32),
                Text('Andamento', style: t.titleLarge),
                const SizedBox(height: 12),
                TraceChart(samples: _samples, height: 220),
                const SizedBox(height: 14),
                _NetShare(stats: stats),
                const SizedBox(height: 32),
                Text('Punti neri', style: t.titleLarge),
                const SizedBox(height: 4),
                Text(
                  spots.isEmpty
                      ? 'Mai rimasto senza rete per più di $blackSpotMinFailures controlli di fila.'
                      : 'Tratti con almeno $blackSpotMinFailures controlli di fila senza risposta. '
                          'Tocca per vederli sulla mappa.',
                  style: muted,
                ),
                const SizedBox(height: 8),
                for (final b in spots) _SpotRow(spot: b, onTap: () => _focus(b)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotRow extends StatelessWidget {
  final BlackSpot spot;
  final VoidCallback onTap;
  const _SpotRow({required this.spot, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final located = spot.lat != null;
    return InkWell(
      onTap: located ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: P.galleria,
              border: Border.all(color: P.corallo, width: 3),
            ),
          ),
          const SizedBox(width: 16),
          Text(fmtHm(spot.startTs), style: t.titleMedium),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              'senza rete per ${fmtDuration(spot.duration + const Duration(seconds: 5))}',
              style: t.bodyMedium!.copyWith(color: P.nebbia),
            ),
          ),
          if (located) const Icon(Icons.place_outlined, color: P.nebbia, size: 20),
        ]),
      ),
    );
  }
}

class _QualityLegend extends StatelessWidget {
  final SessionStats stats;
  const _QualityLegend({required this.stats});

  @override
  Widget build(BuildContext context) {
    if (stats.total == 0) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelMedium!.copyWith(color: P.nebbia);
    return Wrap(spacing: 16, runSpacing: 6, children: [
      for (final q in Quality.values)
        if (stats.byQuality[q]! > 0)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 10,
              height: 10,
              decoration:
                  BoxDecoration(color: qualityColors[q], borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Text('${qualityLabels[q]} ${fmtPct(stats.byQuality[q]! / stats.total)}',
                style: style),
          ]),
    ]);
  }
}

class _NetShare extends StatelessWidget {
  final SessionStats stats;
  const _NetShare({required this.stats});

  @override
  Widget build(BuildContext context) {
    if (stats.total == 0) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelMedium!.copyWith(color: P.nebbia);
    final entries = stats.byNetType.entries.toList()..sort((a, b) => b.value - a.value);
    return Wrap(spacing: 16, runSpacing: 6, children: [
      for (final e in entries)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 14, height: 6, color: netTypeColor(e.key)),
          const SizedBox(width: 6),
          Text('${netTypeLabel(e.key)} ${fmtPct(e.value / stats.total)}', style: style),
        ]),
    ]);
  }
}

class _Figure extends StatelessWidget {
  final String value;
  final String label;
  final Color? color;
  const _Figure({required this.value, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: t.headlineSmall!.copyWith(color: color)),
        Text(label, style: t.labelMedium!.copyWith(color: P.nebbia)),
      ]),
    );
  }
}
