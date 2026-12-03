import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/models.dart';
import '../data/probe_repository.dart';
import 'format.dart';
import 'live_screen.dart';
import 'report_screen.dart';

class HomeScreen extends StatefulWidget {
  final ProbeRepository repo;
  const HomeScreen({super.key, required this.repo});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _SessionRow {
  final Session session;
  final SessionStats stats;
  _SessionRow(this.session, this.stats);
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int? _running;
  List<_SessionRow> _rows = [];
  bool _loading = true;
  bool _busy = false;

  ProbeRepository get repo => widget.repo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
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
    final rows = <_SessionRow>[];
    for (final s in sessions) {
      rows.add(_SessionRow(s, SessionStats.of(await repo.samples(s.id))));
    }
    if (!mounted) return;
    setState(() {
      _running = running;
      _rows = rows;
      _loading = false;
    });
  }

  Future<bool> _ensurePermissions() async {
    final loc = await Permission.locationWhenInUse.request();
    await Permission.notification.request();
    await Permission.phone.request(); // network generation (4G/5G); optional
    if (!loc.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Serve il permesso di posizione per mappare la misura.')));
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
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => LiveScreen(repo: repo, sessionId: id)));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Impossibile avviare: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  Future<void> _stop() async {
    await repo.stop();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _refresh();
  }

  Future<void> _open(Session s) async {
    final page = s.id == _running
        ? LiveScreen(repo: repo, sessionId: s.id)
        : ReportScreen(repo: repo, sessionId: s.id);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _refresh();
  }

  Future<bool> _confirmDelete(Session s) async {
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Eliminare la sessione?'),
            content: Text(fmtDateTime(s.startedAt)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elimina')),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final running = _running != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Connectivity Probe')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : (running ? _stop : _start),
        icon: Icon(running ? Icons.stop : Icons.play_arrow),
        label: Text(running ? 'Stop' : 'Start'),
        backgroundColor: running ? Theme.of(context).colorScheme.errorContainer : null,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: _rows.isEmpty
                  ? ListView(children: const [
                      SizedBox(height: 120),
                      Center(child: Text('Nessuna sessione. Premi Start quando parti.')),
                    ])
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: _rows.length,
                      itemBuilder: (context, i) => _tile(_rows[i]),
                    ),
            ),
    );
  }

  Widget _tile(_SessionRow r) {
    final s = r.session;
    final st = r.stats;
    final isLive = s.id == _running;
    final end = s.endedAt ?? st.lastTs ?? DateTime.now().millisecondsSinceEpoch;
    final dur = Duration(milliseconds: end - s.startedAt);
    final subtitle = st.total == 0
        ? 'Nessun campione'
        : 'RTT med ${fmtMs(st.medianRtt)} · ${fmtPct(st.failRate)} fallite · '
            '${st.blackSpots} punti neri';
    return Dismissible(
      key: ValueKey(s.id),
      direction: isLive ? DismissDirection.none : DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmDelete(s),
      onDismissed: (_) async {
        await repo.deleteSession(s.id);
        _refresh();
      },
      background: Container(
        color: Theme.of(context).colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete),
      ),
      child: ListTile(
        leading: isLive
            ? const Icon(Icons.fiber_manual_record, color: Colors.red)
            : _QualityDot(stats: st),
        title: Text('${fmtDateTime(s.startedAt)} · ${fmtDuration(dur)}'),
        subtitle: Text(isLive ? 'In corso · $subtitle' : subtitle),
        onTap: () => _open(s),
      ),
    );
  }
}

/// Small pie-ish indicator: dominant quality colour.
class _QualityDot extends StatelessWidget {
  final SessionStats stats;
  const _QualityDot({required this.stats});

  @override
  Widget build(BuildContext context) {
    if (stats.total == 0) return const Icon(Icons.circle_outlined);
    final dominant =
        stats.byQuality.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    return Icon(Icons.circle, color: qualityColors[dominant]);
  }
}
