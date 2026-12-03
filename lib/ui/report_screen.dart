import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'rtt_chart.dart';

const _styleUrl = 'https://tiles.openfreemap.org/styles/liberty';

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
    final f = File('${dir.path}/connectivity_session_${widget.sessionId}.csv');
    await f.writeAsString(samplesToCsv(widget.sessionId, _samples));
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'text/csv')],
      subject: 'Connectivity Probe – sessione ${widget.sessionId}',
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
      const CircleLayerProperties(
        circleRadius: 7,
        circleColor: '#111111',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
      ),
    );

    final bounds = _bounds();
    if (bounds != null) {
      await map.moveCamera(CameraUpdate.newLatLngBounds(bounds,
          left: 40, top: 40, right: 40, bottom: 40));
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
    // avoid a degenerate box
    const eps = 0.002;
    return LatLngBounds(
      southwest: LatLng(minLat - eps, minLon - eps),
      northeast: LatLng(maxLat + eps, maxLon + eps),
    );
  }

  static String _hex(Color c) {
    final argb = c.toARGB32();
    return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  }

  void _focus(BlackSpot b) {
    if (b.lat == null) return;
    _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(b.lat!, b.lon!), 14));
  }

  // ---- UI ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final s = _session;
    final stats = SessionStats.of(_samples);
    final spots = findBlackSpots(_samples);
    final hasTrack = _samples.any((x) => x.hasLocation);
    final end = s?.endedAt ?? stats.lastTs ?? 0;
    final start = s?.startedAt ?? stats.firstTs ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(s == null ? 'Report' : fmtDateTime(s.startedAt)),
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
            height: MediaQuery.of(context).size.height * 0.4,
            child: hasTrack
                ? MapLibreMap(
                    styleString: _styleUrl,
                    initialCameraPosition: CameraPosition(
                      target: LatLng(
                        _samples.firstWhere((x) => x.hasLocation).lat!,
                        _samples.firstWhere((x) => x.hasLocation).lon!,
                      ),
                      zoom: 10,
                    ),
                    onMapCreated: (c) => _map = c,
                    onStyleLoadedCallback: _onStyleLoaded,
                  )
                : const Center(child: Text('Nessuna posizione GPS registrata')),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _QualityBar(stats: stats),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _chip('Durata', fmtDuration(Duration(milliseconds: end - start))),
                  _chip('Campioni', '${stats.total}'),
                  _chip('Fallite', '${stats.failed} (${fmtPct(stats.failRate)})'),
                  _chip('RTT mediano', fmtMs(stats.medianRtt)),
                  _chip('RTT p90', fmtMs(stats.p90Rtt)),
                  for (final e in stats.byNetType.entries)
                    _chip(e.key, fmtPct(stats.total == 0 ? 0 : e.value / stats.total)),
                ]),
                const SizedBox(height: 16),
                RttChart(samples: _samples),
                const SizedBox(height: 16),
                Text('Punti neri (≥ $blackSpotMinFailures sonde fallite di fila)',
                    style: Theme.of(context).textTheme.titleMedium),
                if (spots.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Nessuno 🎉'),
                  ),
                for (final b in spots)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.signal_cellular_connected_no_internet_0_bar),
                    title: Text('${fmtTime(b.startTs)} · ${fmtDuration(b.duration)}'
                        ' · ${b.failures} sonde'),
                    subtitle: Text(b.lat == null
                        ? 'Posizione sconosciuta'
                        : '${b.lat!.toStringAsFixed(4)}, ${b.lon!.toStringAsFixed(4)}'),
                    onTap: b.lat == null ? null : () => _focus(b),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String k, String v) => Chip(label: Text('$k: $v'));
}

/// Horizontal stacked bar with the share of each quality class.
class _QualityBar extends StatelessWidget {
  final SessionStats stats;
  const _QualityBar({required this.stats});

  @override
  Widget build(BuildContext context) {
    if (stats.total == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 14,
            child: Row(children: [
              for (final q in Quality.values)
                if (stats.byQuality[q]! > 0)
                  Expanded(
                    flex: stats.byQuality[q]!,
                    child: Container(color: qualityColors[q]),
                  ),
            ]),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(spacing: 12, children: [
          for (final q in Quality.values)
            Text('${qualityLabels[q]} ${fmtPct(stats.byQuality[q]! / stats.total)}',
                style: Theme.of(context).textTheme.labelSmall),
        ]),
      ],
    );
  }
}
