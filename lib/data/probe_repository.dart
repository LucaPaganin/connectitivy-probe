import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Bridge to the native probe service + read access to the shared SQLite DB.
class ProbeRepository {
  ProbeRepository._(this._db);

  static const _channel = MethodChannel('connectivity_probe/service');

  final Database _db;

  static Future<ProbeRepository> open() async {
    final path = await _channel.invokeMethod<String>('dbPath');
    final db = await openDatabase(path!, singleInstance: true);
    // Same schema as ProbeDb.kt (idempotent).
    await db.execute('CREATE TABLE IF NOT EXISTS sessions('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, started_at INTEGER NOT NULL, ended_at INTEGER)');
    await db.execute('CREATE TABLE IF NOT EXISTS samples('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, session_id INTEGER NOT NULL, ts INTEGER NOT NULL, '
        'ok INTEGER NOT NULL, rtt_ms INTEGER, net_type TEXT, rsrp INTEGER, lat REAL, lon REAL, acc REAL)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_samples_session ON samples(session_id, ts)');
    final repo = ProbeRepository._(db);
    await repo._closeOrphans();
    return repo;
  }

  // ---- service control ----------------------------------------------------

  Future<int?> runningSessionId() => _channel.invokeMethod<int>('status');

  Future<int> start() async => (await _channel.invokeMethod<int>('start'))!;

  Future<void> stop() => _channel.invokeMethod<void>('stop');

  // ---- queries -------------------------------------------------------------

  /// Sessions left open by a killed process get closed at their last sample.
  Future<void> _closeOrphans() async {
    final running = await runningSessionId();
    await _db.rawUpdate(
      'UPDATE sessions SET ended_at = COALESCE('
      '(SELECT MAX(ts) FROM samples WHERE samples.session_id = sessions.id), started_at) '
      'WHERE ended_at IS NULL AND id != ?',
      [running ?? -1],
    );
  }

  Future<List<Session>> sessions() async {
    final rows = await _db.query('sessions', orderBy: 'started_at DESC');
    return rows.map(Session.fromRow).toList();
  }

  Future<Session?> session(int id) async {
    final rows = await _db.query('sessions', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Session.fromRow(rows.first);
  }

  Future<List<Sample>> samples(int sessionId) async {
    final rows = await _db.query('samples',
        where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'ts ASC');
    return rows.map(Sample.fromRow).toList();
  }

  Future<void> deleteSession(int id) async {
    await _db.transaction((txn) async {
      await txn.delete('samples', where: 'session_id = ?', whereArgs: [id]);
      await txn.delete('sessions', where: 'id = ?', whereArgs: [id]);
    });
  }
}
