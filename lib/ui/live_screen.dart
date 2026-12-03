import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'report_screen.dart';
import 'rtt_chart.dart';

class LiveScreen extends StatefulWidget {
  final ProbeRepository repo;
  final int sessionId;
  const LiveScreen({super.key, required this.repo, required this.sessionId});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  Timer? _timer;
  List<Sample> _samples = const [];
  int _now = DateTime.now().millisecondsSinceEpoch;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    final samples = await widget.repo.samples(widget.sessionId);
    final running = await widget.repo.runningSessionId();
    if (!mounted) return;
    setState(() {
      _samples = samples;
      _now = DateTime.now().millisecondsSinceEpoch;
    });
    // Stopped from the notification or auto-stop: go to the report.
    // Small grace period right after start, before the service registers the session.
    if (running != widget.sessionId && !_ended && samples.isNotEmpty) {
      _ended = true;
      _timer?.cancel();
      _toReport();
    }
  }

  void _toReport() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ReportScreen(repo: widget.repo, sessionId: widget.sessionId)));
  }

  Future<void> _stop() async {
    _ended = true;
    _timer?.cancel();
    await widget.repo.stop();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) _toReport();
  }

  @override
  Widget build(BuildContext context) {
    final last = _samples.isEmpty ? null : _samples.last;
    final stats = SessionStats.of(_samples);
    final started = _samples.isEmpty ? _now : _samples.first.ts;
    return Scaffold(
      appBar: AppBar(title: const Text('Misura in corso')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _stop,
        icon: const Icon(Icons.stop),
        label: const Text('Stop'),
        backgroundColor: Theme.of(context).colorScheme.errorContainer,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _CurrentCard(last: last),
          const SizedBox(height: 16),
          RttChart(samples: _samples, endTs: _now),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('Durata', fmtDuration(Duration(milliseconds: _now - started))),
            _chip('Campioni', '${stats.total}'),
            _chip('Fallite', '${stats.failed} (${fmtPct(stats.failRate)})'),
            _chip('RTT mediano', fmtMs(stats.medianRtt)),
            _chip('Punti neri', '${stats.blackSpots}'),
          ]),
        ],
      ),
    );
  }

  Widget _chip(String k, String v) => Chip(label: Text('$k: $v'));
}

class _CurrentCard extends StatelessWidget {
  final Sample? last;
  const _CurrentCard({required this.last});

  @override
  Widget build(BuildContext context) {
    final s = last;
    final t = Theme.of(context).textTheme;
    if (s == null) {
      return const Card(
          child: Padding(
              padding: EdgeInsets.all(20), child: Text('In attesa del primo campione…')));
    }
    final color = qualityColors[s.quality]!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 16,
              height: 64,
              decoration:
                  BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.ok ? '${s.rttMs} ms' : 'Nessuna risposta', style: t.headlineMedium),
                  Text('${s.netType}'
                      '${s.rsrp != null ? ' · RSRP ${s.rsrp} dBm' : ''}'
                      ' · ${qualityLabels[s.quality]}'),
                  Text(
                    s.hasLocation
                        ? 'GPS ${s.lat!.toStringAsFixed(4)}, ${s.lon!.toStringAsFixed(4)}'
                            '${s.acc != null ? ' (±${s.acc!.toStringAsFixed(0)} m)' : ''}'
                        : 'GPS: nessun fix',
                    style: t.bodySmall,
                  ),
                  Text('Ultimo campione ${fmtTime(s.ts)}', style: t.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
