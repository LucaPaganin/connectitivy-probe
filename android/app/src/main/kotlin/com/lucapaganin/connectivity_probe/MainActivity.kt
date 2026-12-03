package com.lucapaganin.connectivity_probe

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "connectivity_probe/service")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "dbPath" -> {
                            ProbeDb.get(this) // ensure schema exists
                            result.success(ProbeDb.file(this).absolutePath)
                        }
                        "status" -> result.success(ProbeService.currentSessionId)
                        "start" -> {
                            val running = ProbeService.currentSessionId
                            if (running != null) {
                                result.success(running)
                            } else {
                                val sid = ProbeDb.createSession(this, System.currentTimeMillis())
                                val i = Intent(this, ProbeService::class.java)
                                    .setAction(ProbeService.ACTION_START)
                                    .putExtra(ProbeService.EXTRA_SESSION_ID, sid)
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    startForegroundService(i)
                                } else {
                                    startService(i)
                                }
                                result.success(sid)
                            }
                        }
                        "stop" -> {
                            if (ProbeService.currentSessionId != null) {
                                startService(
                                    Intent(this, ProbeService::class.java).setAction(ProbeService.ACTION_STOP)
                                )
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("probe_error", e.message, null)
                }
            }
    }
}
