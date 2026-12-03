package com.lucapaganin.connectivity_probe

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.telephony.CellSignalStrengthLte
import android.telephony.CellSignalStrengthNr
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Foreground service: every INTERVAL_MS performs an HTTP probe on the active network and stores
 * a sample (RTT, ok, network type, RSRP, last GPS fix) in SQLite.
 */
class ProbeService : Service() {

    companion object {
        const val ACTION_START = "com.lucapaganin.connectivity_probe.START"
        const val ACTION_STOP = "com.lucapaganin.connectivity_probe.STOP"
        const val EXTRA_SESSION_ID = "session_id"

        private const val CHANNEL_ID = "probe"
        private const val NOTIF_ID = 1
        private const val INTERVAL_MS = 5_000L
        private const val TIMEOUT_MS = 3_000
        private const val MAX_DURATION_MS = 3L * 3600 * 1000
        private const val LOCATION_MAX_AGE_MS = 60_000L
        private const val PROBE_URL = "https://connectivitycheck.gstatic.com/generate_204"

        @Volatile
        var currentSessionId: Long? = null
            private set
    }

    private var executor: ScheduledExecutorService? = null
    private var tickFuture: ScheduledFuture<*>? = null
    private var autoStopFuture: ScheduledFuture<*>? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile
    private var lastLocation: Location? = null
    private var failures = 0
    private var samples = 0

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            val prev = lastLocation
            // Prefer GPS fixes; accept network fixes only if no recent better fix.
            if (prev == null || location.provider == LocationManager.GPS_PROVIDER ||
                location.time - prev.time > 15_000 || location.accuracy <= prev.accuracy
            ) {
                lastLocation = location
            }
        }

        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}

        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSession()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val sid = intent.getLongExtra(EXTRA_SESSION_ID, -1L)
                // startForeground must be called promptly after startForegroundService.
                goForeground("Avvio…")
                if (currentSessionId == null && sid > 0) startSession(sid)
            }
            else -> {
                if (currentSessionId == null) stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun startSession(sid: Long) {
        currentSessionId = sid
        failures = 0
        samples = 0
        acquireWakeLock()
        startLocationUpdates()
        val ex = Executors.newSingleThreadScheduledExecutor()
        executor = ex
        tickFuture = ex.scheduleAtFixedRate({ safeTick() }, 0, INTERVAL_MS, TimeUnit.MILLISECONDS)
        autoStopFuture = ex.schedule({
            val i = Intent(this, ProbeService::class.java).setAction(ACTION_STOP)
            startService(i)
        }, MAX_DURATION_MS, TimeUnit.MILLISECONDS)
    }

    private fun stopSession() {
        val sid = currentSessionId
        currentSessionId = null
        tickFuture?.cancel(false)
        autoStopFuture?.cancel(false)
        executor?.shutdown()
        executor = null
        stopLocationUpdates()
        if (sid != null) ProbeDb.endSession(this, sid, System.currentTimeMillis())
        releaseWakeLock()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        if (currentSessionId != null) stopSession()
        super.onDestroy()
    }

    // ---- measurement -------------------------------------------------------------------------

    private fun safeTick() {
        try {
            tick()
        } catch (t: Throwable) {
            // never let the scheduler die
        }
    }

    private fun tick() {
        val sid = currentSessionId ?: return
        val ts = System.currentTimeMillis()
        val rtt = probe()
        val net = netType()
        val rsrp = if (net == "5G" || net == "4G" || net == "3G" || net == "2G" || net == "CELL") rsrp() else null
        val loc = lastLocation?.takeIf { ts - it.time <= LOCATION_MAX_AGE_MS }
        ProbeDb.insertSample(
            this,
            ProbeDb.Sample(
                sessionId = sid,
                ts = ts,
                ok = rtt != null,
                rttMs = rtt,
                netType = net,
                rsrp = rsrp,
                lat = loc?.latitude,
                lon = loc?.longitude,
                acc = loc?.accuracy,
            )
        )
        samples++
        if (rtt == null) failures++
        if (currentSessionId == sid) {
            val txt = (if (rtt != null) "$rtt ms" else "nessuna risposta") +
                " · $net · fallite $failures/$samples"
            notify(txt)
        }
    }

    /** Returns RTT in ms, or null if the probe failed or exceeded the timeout. */
    private fun probe(): Int? {
        val start = SystemClock.elapsedRealtime()
        var conn: HttpURLConnection? = null
        return try {
            conn = URL(PROBE_URL).openConnection() as HttpURLConnection
            conn.connectTimeout = TIMEOUT_MS
            conn.readTimeout = TIMEOUT_MS
            conn.useCaches = false
            conn.instanceFollowRedirects = false
            conn.setRequestProperty("Cache-Control", "no-cache")
            val code = conn.responseCode
            try {
                conn.inputStream.close()
            } catch (_: Exception) {
            }
            val elapsed = (SystemClock.elapsedRealtime() - start).toInt()
            if (code == 204 && elapsed <= TIMEOUT_MS) elapsed else null
        } catch (e: Exception) {
            conn?.disconnect()
            null
        }
    }

    private fun netType(): String {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val n = cm.activeNetwork ?: return "NONE"
        val caps = cm.getNetworkCapabilities(n) ?: return "NONE"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "WIFI"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> cellGeneration()
            else -> "OTHER"
        }
    }

    private fun telephony(): TelephonyManager {
        val tm = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        val subId = SubscriptionManager.getDefaultDataSubscriptionId()
        return if (subId != SubscriptionManager.INVALID_SUBSCRIPTION_ID) tm.createForSubscriptionId(subId) else tm
    }

    @SuppressLint("MissingPermission")
    private fun cellGeneration(): String {
        val type = try {
            telephony().dataNetworkType
        } catch (e: SecurityException) {
            return "CELL"
        }
        return when (type) {
            TelephonyManager.NETWORK_TYPE_NR -> "5G"
            TelephonyManager.NETWORK_TYPE_LTE, TelephonyManager.NETWORK_TYPE_IWLAN -> "4G"
            TelephonyManager.NETWORK_TYPE_HSPAP, TelephonyManager.NETWORK_TYPE_HSPA,
            TelephonyManager.NETWORK_TYPE_HSDPA, TelephonyManager.NETWORK_TYPE_HSUPA,
            TelephonyManager.NETWORK_TYPE_UMTS, TelephonyManager.NETWORK_TYPE_EVDO_0,
            TelephonyManager.NETWORK_TYPE_EVDO_A, TelephonyManager.NETWORK_TYPE_EVDO_B,
            TelephonyManager.NETWORK_TYPE_EHRPD, TelephonyManager.NETWORK_TYPE_TD_SCDMA -> "3G"
            TelephonyManager.NETWORK_TYPE_GPRS, TelephonyManager.NETWORK_TYPE_EDGE,
            TelephonyManager.NETWORK_TYPE_CDMA, TelephonyManager.NETWORK_TYPE_1xRTT,
            TelephonyManager.NETWORK_TYPE_IDEN, TelephonyManager.NETWORK_TYPE_GSM -> "2G"
            else -> "CELL"
        }
    }

    /** RSRP in dBm of the serving NR or LTE cell, if available (API 29+). */
    private fun rsrp(): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val ss = try {
            telephony().signalStrength
        } catch (e: SecurityException) {
            null
        } ?: return null
        for (c in ss.cellSignalStrengths) {
            if (c is CellSignalStrengthNr && c.ssRsrp != Int.MAX_VALUE) return c.ssRsrp
        }
        for (c in ss.cellSignalStrengths) {
            if (c is CellSignalStrengthLte && c.rsrp != Int.MAX_VALUE) return c.rsrp
        }
        return null
    }

    // ---- location ----------------------------------------------------------------------------

    @SuppressLint("MissingPermission")
    private fun startLocationUpdates() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            try {
                if (lm.isProviderEnabled(p)) {
                    lm.requestLocationUpdates(p, 2_000L, 0f, locationListener, Looper.getMainLooper())
                }
            } catch (_: SecurityException) {
            } catch (_: IllegalArgumentException) {
            }
        }
    }

    private fun stopLocationUpdates() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        try {
            lm.removeUpdates(locationListener)
        } catch (_: Exception) {
        }
    }

    // ---- wake lock & notification ------------------------------------------------------------

    private fun acquireWakeLock() {
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ConnectivityProbe::session").apply {
            setReferenceCounted(false)
            acquire(MAX_DURATION_MS + 60_000L)
        }
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.takeIf { it.isHeld }?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun goForeground(text: String) {
        val n = buildNotification(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun notify(text: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildNotification(text))
    }

    private fun buildNotification(text: String): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Misura connessione", NotificationManager.IMPORTANCE_LOW)
                )
            }
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ProbeService::class.java).setAction(ACTION_STOP), flags
        )
        val stopAction = Notification.Action.Builder(
            Icon.createWithResource(this, R.drawable.ic_stat_probe), "Stop", stop
        ).build()
        return builder
            .setSmallIcon(R.drawable.ic_stat_probe)
            .setContentTitle("Misura connessione in corso")
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .addAction(stopAction)
            .build()
    }
}
