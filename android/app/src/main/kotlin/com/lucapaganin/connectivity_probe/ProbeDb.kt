package com.lucapaganin.connectivity_probe

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import java.io.File

/**
 * SQLite shared between the native probe engine (writer) and the Flutter UI (reader, via sqflite).
 * Schema is created idempotently on both sides; keep it in sync with lib/data/db.dart.
 */
object ProbeDb {
    const val NAME = "probe.db"

    @Volatile
    private var db: SQLiteDatabase? = null

    fun file(ctx: Context): File = ctx.getDatabasePath(NAME)

    fun get(ctx: Context): SQLiteDatabase =
        db ?: synchronized(this) { db ?: open(ctx.applicationContext).also { db = it } }

    private fun open(ctx: Context): SQLiteDatabase {
        val f = file(ctx)
        f.parentFile?.mkdirs()
        val d = SQLiteDatabase.openOrCreateDatabase(f, null)
        d.enableWriteAheadLogging()
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS sessions(" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, started_at INTEGER NOT NULL, ended_at INTEGER)"
        )
        d.execSQL(
            "CREATE TABLE IF NOT EXISTS samples(" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, session_id INTEGER NOT NULL, ts INTEGER NOT NULL, " +
                "ok INTEGER NOT NULL, rtt_ms INTEGER, net_type TEXT, rsrp INTEGER, lat REAL, lon REAL, acc REAL)"
        )
        d.execSQL("CREATE INDEX IF NOT EXISTS idx_samples_session ON samples(session_id, ts)")
        return d
    }

    fun createSession(ctx: Context, startedAt: Long): Long {
        val v = ContentValues().apply { put("started_at", startedAt) }
        return get(ctx).insert("sessions", null, v)
    }

    fun endSession(ctx: Context, id: Long, endedAt: Long) {
        val v = ContentValues().apply { put("ended_at", endedAt) }
        get(ctx).update("sessions", v, "id = ?", arrayOf(id.toString()))
    }

    fun insertSample(ctx: Context, s: Sample) {
        val v = ContentValues().apply {
            put("session_id", s.sessionId)
            put("ts", s.ts)
            put("ok", if (s.ok) 1 else 0)
            if (s.rttMs != null) put("rtt_ms", s.rttMs) else putNull("rtt_ms")
            put("net_type", s.netType)
            if (s.rsrp != null) put("rsrp", s.rsrp) else putNull("rsrp")
            if (s.lat != null) put("lat", s.lat) else putNull("lat")
            if (s.lon != null) put("lon", s.lon) else putNull("lon")
            if (s.acc != null) put("acc", s.acc) else putNull("acc")
        }
        get(ctx).insert("samples", null, v)
    }

    data class Sample(
        val sessionId: Long,
        val ts: Long,
        val ok: Boolean,
        val rttMs: Int?,
        val netType: String,
        val rsrp: Int?,
        val lat: Double?,
        val lon: Double?,
        val acc: Float?,
    )
}
