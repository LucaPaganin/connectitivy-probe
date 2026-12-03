import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'report_screen.dart';
import 'theme.dart';
import 'trace_chart.dart';

class LiveScreen extends StatefulWidget {
  final ProbeRepository repo;
  final int sessionId;
  const LiveScreen({super.key, required this.repo, required this.sessionId});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  Timer? _poller;
  Timer? _clock;
  List<Sample> _samples = const [];
  int? _startedAt;
  bool _ended = false;
  bool _stopping = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _poller = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _poller?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    final session = _startedAt == null ? await widget.repo.session(widget.sessionId) : null;
    final samples = await widget.repo.samples(widget.sessionId);
    final running = await widget.repo.runningSessionId();
    if (!mounted) return;
    if (samples.length != _samples.length || session != null) {
      setState(() {
        _samples = samples;
        _startedAt ??= session?.startedAt;
      });
    }
    // Stopped from the notification or by the 3 h limit: show the report.
    if (running != widget.sessionId && !_ended && samples.isNotEmpty) _toReport();
  }

  void _toReport() {
    _ended = true;
    _poller?.cancel();
    Navigator.of(context).pushReplacement(
        appRoute(ReportScreen(repo: widget.repo, sessionId: widget.sessionId)));
  }

  Future<void> _stop() async {
    setState(() => _stopping = true);
    _ended = true;
    _poller?.cancel();
    await widget.repo.stop();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) {
      Navigator.of(context).pushReplacement(
          appRoute(ReportScreen(repo: widget.repo, sessionId: widget.sessionId)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _samples.isEmpty ? null : _samples.last;
    final stats = SessionStats.of(_samples);
    final elapsed = Duration(milliseconds: now - (_startedAt ?? now));

    return Scaffold(
      appBar: AppBar(
        title: const Text('In viaggio'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Center(
              child: Text(fmtClock(elapsed),
                  style: t.titleMedium!.copyWith(color: P.nebbia)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                children: [
                  _Reading(last: last),
                  const SizedBox(height: 28),
                  TraceChart(samples: _samples, live: true, height: 250),
                  const SizedBox(height: 28),
                  Row(children: [
                    _Figure(value: '${stats.total}', label: 'controlli'),
                    _Figure(
                      value: fmtPct(stats.failRate),
                      label: 'senza risposta',
                      color: stats.failed > 0 ? P.corallo : null,
                    ),
                    _Figure(
                      value: '${stats.blackSpots}',
                      label: stats.blackSpots == 1 ? 'punto nero' : 'punti neri',
                    ),
                  ]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: P.vagoneAlto,
                  foregroundColor: P.corallo,
                ),
                onPressed: _stopping ? null : _stop,
                icon: const Icon(Icons.stop_rounded, size: 28),
                label: const Text('Ferma e vedi il report'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The big current reading: RTT tweens to each new value, colour follows quality.
class _Reading extends StatelessWidget {
  final Sample? last;
  const _Reading({required this.last});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = last;
    final reduce = MediaQuery.of(context).disableAnimations;
    final dur = reduce ? Duration.zero : const Duration(milliseconds: 700);
    final color = s == null ? P.nebbia : qualityColors[s.quality]!;
    final facts = <String>[
      if (s != null) netTypeLabel(s.netType),
      if (s?.rsrp != null) 'segnale ${s!.rsrp} dBm',
      if (s != null) s.hasLocation ? 'GPS ±${s.acc?.round() ?? '?'} m' : 'GPS in attesa',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: color),
          duration: dur,
          builder: (context, c, _) => Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (s == null)
                Text('–', style: t.displayLarge!.copyWith(color: c))
              else if (!s.ok)
                Text('—', style: t.displayLarge!.copyWith(color: c))
              else
                TweenAnimationBuilder<double>(
                  tween: Tween(end: s.rttMs!.toDouble()),
                  duration: dur,
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => Text('${v.round()}',
                      style: t.displayLarge!.copyWith(color: c)),
                ),
              const SizedBox(width: 10),
              Text(
                s == null ? '' : (s.ok ? 'ms' : 'nessuna risposta'),
                style: t.headlineSmall!.copyWith(color: c),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          s == null ? 'Primo controllo in corso' : facts.join('   '),
          style: t.bodyMedium!.copyWith(color: P.nebbia),
        ),
      ],
    );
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
