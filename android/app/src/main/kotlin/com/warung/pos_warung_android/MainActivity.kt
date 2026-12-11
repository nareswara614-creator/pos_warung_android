package com.warung.pos_warung_android

import android.os.Environment
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "pos_warung/device_storage"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAvailableBytes" -> {
                    try {
                        val stat = StatFs(Environment.getDataDirectory().absolutePath)
                        result.success(stat.availableBytes)
                    } catch (error: Exception) {
                        result.error("STORAGE_ERROR", error.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
