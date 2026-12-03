import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'live_screen.dart';
import 'report_screen.dart';
import 'theme.dart';
import 'trace_chart.dart';

class HomeScreen extends StatefulWidget {
  final ProbeRepository repo;
  const HomeScreen({super.key, required this.repo});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _Trip {
  final Session session;
  final List<Sample> samples;
  final SessionStats stats;
  _Trip(this.session, this.samples) : stats = SessionStats.of(samples);
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int? _running;
  List<_Trip> _trips = [];
  bool _loaded = false;
  bool _busy = false;
  Timer? _timer;

  ProbeRepository get repo => widget.repo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    // keep the "in corso" row fresh
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_running != null) _refresh();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final running = await repo.runningSessionId();
    final sessions = await repo.sessions();
    final trips = <_Trip>[];
    for (final s in sessions) {
      trips.add(_Trip(s, await repo.samples(s.id)));
    }
    if (!mounted) return;
    setState(() {
      _running = running;
      _trips = trips;
      _loaded = true;
    });
  }

  Future<bool> _ensurePermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    await Permission.notification.request();
    await Permission.phone.request(); // 4G/5G detection; optional
    if (!loc.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Senza la posizione non posso dirti dove prende male. Concedila e riprova.')));
      }
      if (loc.isPermanentlyDenied) await openAppSettings();
      return false;
    }
    return true;
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await _ensurePermissions()) return;
      final id = await repo.start();
      if (!mounted) return;
      await Navigator.of(context).push(appRoute(LiveScreen(repo: repo, sessionId: id)));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('La misura non è partita: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  Future<void> _open(_Trip t) async {
    final page = t.session.id == _running
        ? LiveScreen(repo: repo, sessionId: t.session.id)
        : ReportScreen(repo: repo, sessionId: t.session.id);
    await Navigator.of(context).push(appRoute(page));
    _refresh();
  }

  Future<bool> _confirmDelete(Session s) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Eliminare questo viaggio?'),
          content: Text('Il viaggio di ${fmtDateTime(s.startedAt)} sparirà dallo storico.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: P.corallo, minimumSize: const Size(0, 44)),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Elimina'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final running = _running != null;
    final past = _trips.where((x) => x.session.id != _running).toList();
    final live = running ? _trips.where((x) => x.session.id == _running).firstOrNull : null;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: P.mare,
          backgroundColor: P.vagone,
          onRefresh: _refresh,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quanto prende\nil treno?', style: t.displaySmall),
                      const SizedBox(height: 24),
                      if (live != null)
                        _LiveRow(trip: live, onTap: () => _open(live))
                      else
                        FilledButton.icon(
                          onPressed: _busy ? null : _start,
                          icon: const Icon(Icons.play_arrow_rounded, size: 28),
                          label: const Text('Inizia a misurare'),
                        ),
                      const SizedBox(height: 36),
                      if (_loaded && past.isNotEmpty)
                        Text('Viaggi', style: t.titleLarge!.copyWith(color: P.nebbia)),
                    ],
                  ),
                ),
              ),
              if (_loaded && past.isEmpty && !running)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      'Avvia la misura quando sali sul treno e fermala quando scendi. '
                      'Ogni 5 secondi controllo se internet risponde e quanto ci mette, '
                      'e segno dove sei.',
                      style: t.bodyMedium!.copyWith(color: P.nebbia),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 48),
                sliver: SliverList.builder(
                  itemCount: past.length,
                  itemBuilder: (context, i) => _tripRow(past[i]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tripRow(_Trip trip) {
    final s = trip.session;
    return Dismissible(
      key: ValueKey(s.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmDelete(s),
      onDismissed: (_) async {
        await repo.deleteSession(s.id);
        _refresh();
      },
      background: Container(
        color: P.corallo.withValues(alpha: 0.18),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 28),
        child: const Icon(Icons.delete_outline, color: P.corallo),
      ),
      child: _TripRow(trip: trip, onTap: () => _open(trip)),
    );
  }
}

class _TripRow extends StatelessWidget {
  final _Trip trip;
  final VoidCallback onTap;
  const _TripRow({required this.trip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = trip.session;
    final st = trip.stats;
    final end = s.endedAt ?? st.lastTs ?? s.startedAt;
    final muted = t.labelMedium!.copyWith(color: P.nebbia);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(child: Text(fmtDateTime(s.startedAt), style: t.titleMedium)),
                Text(fmtDuration(Duration(milliseconds: end - s.startedAt)), style: muted),
              ],
            ),
            const SizedBox(height: 10),
            TripStrip(samples: trip.samples),
            const SizedBox(height: 10),
            if (st.total == 0)
              Text('Nessuna misura registrata', style: muted)
            else
              Wrap(spacing: 18, runSpacing: 4, children: [
                Text('mediana ${fmtMs(st.medianRtt)}', style: muted),
                Text('${fmtPct(st.failRate)} senza risposta', style: muted),
                Text(
                  st.blackSpots == 0
                      ? 'nessun punto nero'
                      : st.blackSpots == 1
                          ? '1 punto nero'
                          : '${st.blackSpots} punti neri',
                  style: muted.copyWith(color: st.blackSpots > 0 ? P.corallo : P.nebbia),
                ),
              ]),
          ],
        ),
      ),
    );
  }
}

class _LiveRow extends StatelessWidget {
  final _Trip trip;
  final VoidCallback onTap;
  const _LiveRow({required this.trip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final last = trip.samples.isEmpty ? null : trip.samples.last;
    final since = DateTime.now().millisecondsSinceEpoch - trip.session.startedAt;
    return Material(
      color: P.vagone,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: P.mare, width: 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sto misurando da ${fmtDuration(Duration(milliseconds: since))}',
                    style: t.titleMedium),
                const SizedBox(height: 4),
                Text(
                  last == null
                      ? 'In attesa del primo campione'
                      : last.ok
                          ? 'Ultima risposta in ${last.rttMs} ms su ${netTypeLabel(last.netType)}'
                          : 'Nessuna risposta all\'ultimo tentativo',
                  style: t.bodySmall!.copyWith(color: P.nebbia),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right, color: P.mare),
          ]),
        ),
      ),
    );
  }
}
