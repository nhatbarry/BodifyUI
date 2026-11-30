package com.codeforany.fitness

import android.app.usage.StorageStatsManager
import android.content.Context
import android.net.TrafficStats
import android.os.Process
import android.os.SystemClock
import android.os.storage.StorageManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity, not FlutterActivity: the Health Connect permission
// screen is launched through an ActivityResult contract, which only a
// FragmentActivity can register. With the plain activity the request
// silently returns "denied".
class MainActivity: FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The settings screen's performance figures: time since the process
        // started, this app's storage, its network traffic since boot.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bodify/perf")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "uptime" -> result.success(
                        mapOf(
                            "since_start_ms" to
                                (SystemClock.elapsedRealtime() - Process.getStartElapsedRealtime())
                        )
                    )
                    "stats" -> Thread {
                        val stats = try { stats() } catch (e: Exception) { emptyMap<String, Any?>() }
                        runOnUiThread { result.success(stats) }
                    }.start()
                    else -> result.notImplemented()
                }
            }
    }

    private fun dirSize(dir: File): Pair<Long, Int> {
        if (!dir.exists()) return Pair(0L, 0)
        var bytes = 0L
        var files = 0
        dir.walkTopDown().filter { it.isFile }.forEach { bytes += it.length(); files++ }
        return Pair(bytes, files)
    }

    private fun stats(): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>()
        val uid = Process.myUid()
        out["apk_bytes"] = File(applicationInfo.sourceDir).length()
        try {
            val ssm = getSystemService(Context.STORAGE_STATS_SERVICE) as StorageStatsManager
            // Own package: no permission needed.
            val s = ssm.queryStatsForPackage(StorageManager.UUID_DEFAULT, packageName, Process.myUserHandle())
            out["app_bytes"] = s.appBytes
            out["data_bytes"] = s.dataBytes
            out["cache_bytes"] = s.cacheBytes
        } catch (e: Exception) {
            // Some vendors refuse even the own-package query; the rest still shows.
        }
        // flutter_cache_manager keeps each store in cacheDir/<key>.
        val (imgBytes, imgFiles) = dirSize(File(cacheDir, "bodify-exercise-media"))
        val (vidBytes, vidFiles) = dirSize(File(cacheDir, "bodify-exercise-video"))
        out["image_cache_bytes"] = imgBytes
        out["image_cache_files"] = imgFiles
        out["video_cache_bytes"] = vidBytes
        out["video_cache_files"] = vidFiles
        val rx = TrafficStats.getUidRxBytes(uid)
        val tx = TrafficStats.getUidTxBytes(uid)
        out["rx_bytes"] = if (rx == TrafficStats.UNSUPPORTED.toLong()) null else rx
        out["tx_bytes"] = if (tx == TrafficStats.UNSUPPORTED.toLong()) null else tx
        return out
    }
}
