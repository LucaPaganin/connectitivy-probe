/// Data model and pure analysis logic (no Flutter imports, unit-testable).
library;

enum Quality { good, medium, poor, down }

/// Thresholds from SPEC.md.
const int goodMaxMs = 150;
const int mediumMaxMs = 500;

/// Minimum number of consecutive failed probes that make a "black spot".
const int blackSpotMinFailures = 3;

class Sample {
  final int ts;
  final bool ok;
  final int? rttMs;
  final String netType;
  final int? rsrp;
  final double? lat;
  final double? lon;
  final double? acc;

  const Sample({
    required this.ts,
    required this.ok,
    this.rttMs,
    this.netType = 'NONE',
    this.rsrp,
    this.lat,
    this.lon,
    this.acc,
  });

  bool get hasLocation => lat != null && lon != null;

  Quality get quality => classify(ok, rttMs);

  factory Sample.fromRow(Map<String, Object?> r) => Sample(
        ts: r['ts'] as int,
        ok: (r['ok'] as int) == 1,
        rttMs: r['rtt_ms'] as int?,
        netType: (r['net_type'] as String?) ?? 'NONE',
        rsrp: r['rsrp'] as int?,
        lat: (r['lat'] as num?)?.toDouble(),
        lon: (r['lon'] as num?)?.toDouble(),
        acc: (r['acc'] as num?)?.toDouble(),
      );
}

Quality classify(bool ok, int? rttMs) {
  if (!ok || rttMs == null) return Quality.down;
  if (rttMs < goodMaxMs) return Quality.good;
  if (rttMs <= mediumMaxMs) return Quality.medium;
  return Quality.poor;
}

class Session {
  final int id;
  final int startedAt;
  final int? endedAt;

  const Session({required this.id, required this.startedAt, this.endedAt});

  factory Session.fromRow(Map<String, Object?> r) => Session(
        id: r['id'] as int,
        startedAt: r['started_at'] as int,
        endedAt: r['ended_at'] as int?,
      );
}

class BlackSpot {
  final int startTs;
  final int endTs;
  final int failures;

  /// Location of the first sample of the run with a fix (if any).
  final double? lat;
  final double? lon;

  const BlackSpot({
    required this.startTs,
    required this.endTs,
    required this.failures,
    this.lat,
    this.lon,
  });

  Duration get duration => Duration(milliseconds: endTs - startTs);
}

/// Runs of >= [minFailures] consecutive failed probes.
List<BlackSpot> findBlackSpots(List<Sample> samples,
    {int minFailures = blackSpotMinFailures}) {
  final out = <BlackSpot>[];
  var i = 0;
  while (i < samples.length) {
    if (samples[i].ok) {
      i++;
      continue;
    }
    var j = i;
    while (j < samples.length && !samples[j].ok) {
      j++;
    }
    final run = samples.sublist(i, j);
    if (run.length >= minFailures) {
      final withLoc = run.where((s) => s.hasLocation);
      final first = withLoc.isEmpty ? null : withLoc.first;
      out.add(BlackSpot(
        startTs: run.first.ts,
        endTs: run.last.ts,
        failures: run.length,
        lat: first?.lat,
        lon: first?.lon,
      ));
    }
    i = j;
  }
  return out;
}

class SessionStats {
  final int total;
  final int failed;
  final int? medianRtt;
  final int? p90Rtt;
  final int blackSpots;
  final Map<Quality, int> byQuality;
  final Map<String, int> byNetType;
  final int? firstTs;
  final int? lastTs;

  const SessionStats({
    required this.total,
    required this.failed,
    required this.medianRtt,
    required this.p90Rtt,
    required this.blackSpots,
    required this.byQuality,
    required this.byNetType,
    required this.firstTs,
    required this.lastTs,
  });

  double get failRate => total == 0 ? 0 : failed / total;

  static SessionStats of(List<Sample> samples) {
    final rtts = samples
        .where((s) => s.ok && s.rttMs != null)
        .map((s) => s.rttMs!)
        .toList()
      ..sort();
    final byQ = {for (final q in Quality.values) q: 0};
    final byNet = <String, int>{};
    for (final s in samples) {
      byQ[s.quality] = byQ[s.quality]! + 1;
      byNet[s.netType] = (byNet[s.netType] ?? 0) + 1;
    }
    return SessionStats(
      total: samples.length,
      failed: samples.where((s) => !s.ok).length,
      medianRtt: percentile(rtts, 0.5),
      p90Rtt: percentile(rtts, 0.9),
      blackSpots: findBlackSpots(samples).length,
      byQuality: byQ,
      byNetType: byNet,
      firstTs: samples.isEmpty ? null : samples.first.ts,
      lastTs: samples.isEmpty ? null : samples.last.ts,
    );
  }
}

/// Nearest-rank percentile on an already sorted list.
int? percentile(List<int> sorted, double p) {
  if (sorted.isEmpty) return null;
  final idx = ((sorted.length - 1) * p).round();
  return sorted[idx.clamp(0, sorted.length - 1)];
}

/// Consecutive located samples grouped into polylines of uniform quality.
/// Each segment from sample k-1 to k takes the quality of sample k.
class TrackSegment {
  final Quality quality;
  final List<List<double>> coords; // [lon, lat]
  TrackSegment(this.quality, this.coords);
}

List<TrackSegment> buildTrack(List<Sample> samples) {
  final located = samples.where((s) => s.hasLocation).toList();
  final out = <TrackSegment>[];
  for (var k = 1; k < located.length; k++) {
    final a = located[k - 1];
    final b = located[k];
    final q = b.quality;
    if (out.isNotEmpty && out.last.quality == q) {
      out.last.coords.add([b.lon!, b.lat!]);
    } else {
      out.add(TrackSegment(q, [
        [a.lon!, a.lat!],
        [b.lon!, b.lat!],
      ]));
    }
  }
  return out;
}

String samplesToCsv(int sessionId, List<Sample> samples) {
  final b = StringBuffer(
      'session_id,ts_iso,ts_ms,ok,rtt_ms,net_type,rsrp_dbm,lat,lon,acc_m,quality\n');
  for (final s in samples) {
    b.writeln([
      sessionId,
      DateTime.fromMillisecondsSinceEpoch(s.ts).toIso8601String(),
      s.ts,
      s.ok ? 1 : 0,
      s.rttMs ?? '',
      s.netType,
      s.rsrp ?? '',
      s.lat ?? '',
      s.lon ?? '',
      s.acc?.toStringAsFixed(1) ?? '',
      s.quality.name,
    ].join(','));
  }
  return b.toString();
}
