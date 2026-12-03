import 'package:connectivity_probe/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Sample ok(int t, int rtt, {double? lat, double? lon}) =>
    Sample(ts: t * 5000, ok: true, rttMs: rtt, netType: '4G', lat: lat, lon: lon);

Sample ko(int t, {double? lat, double? lon}) =>
    Sample(ts: t * 5000, ok: false, netType: 'NONE', lat: lat, lon: lon);

void main() {
  test('classify', () {
    expect(classify(true, 80), Quality.good);
    expect(classify(true, 150), Quality.medium);
    expect(classify(true, 500), Quality.medium);
    expect(classify(true, 501), Quality.poor);
    expect(classify(false, null), Quality.down);
  });

  test('black spots need >= 3 consecutive failures', () {
    final s = [
      ok(0, 50),
      ko(1),
      ko(2),
      ok(3, 60),
      ko(4, lat: 44.3, lon: 8.4),
      ko(5),
      ko(6),
      ko(7),
      ok(8, 70),
    ];
    final spots = findBlackSpots(s);
    expect(spots.length, 1);
    expect(spots.single.failures, 4);
    expect(spots.single.lat, 44.3);
    expect(spots.single.duration, const Duration(seconds: 15));
  });

  test('stats', () {
    final st = SessionStats.of([ok(0, 100), ok(1, 300), ok(2, 200), ko(3)]);
    expect(st.total, 4);
    expect(st.failed, 1);
    expect(st.medianRtt, 200);
    expect(st.failRate, 0.25);
    expect(st.blackSpots, 0);
  });

  test('track merges consecutive segments of same quality', () {
    final s = [
      ok(0, 50, lat: 1, lon: 1),
      ok(1, 60, lat: 2, lon: 2),
      ok(2, 70, lat: 3, lon: 3),
      ok(3, 900, lat: 4, lon: 4),
      ko(4), // no location: skipped
      ok(5, 40, lat: 5, lon: 5),
    ];
    final t = buildTrack(s);
    expect(t.map((x) => x.quality).toList(),
        [Quality.good, Quality.poor, Quality.good]);
    expect(t.first.coords.length, 3);
  });

  test('csv', () {
    final csv = samplesToCsv(7, [ok(0, 42, lat: 1.5, lon: 2.5), ko(1)]);
    final lines = csv.trim().split('\n');
    expect(lines.length, 3);
    expect(lines[1].split(',')[4], '42');
    expect(lines[2].split(',').last, 'down');
  });
}
