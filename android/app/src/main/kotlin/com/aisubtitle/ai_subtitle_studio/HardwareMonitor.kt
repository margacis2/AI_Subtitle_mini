package com.aisubtitle.ai_subtitle_studio

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.Environment
import android.os.PowerManager
import android.os.Process
import android.os.StatFs
import java.io.File

object HardwareMonitor {

    private var prevCpuTotal: Long = 0L
    private var prevCpuIdle: Long = 0L

    fun collectDiagnostics(context: Context): Map<String, Any?> {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am.getMemoryInfo(memInfo)

        // Genuine process memory footprint via ActivityManager / Debug (KB -> MB)
        var appMemoryMb: Double? = null
        try {
            val pidMem = am.getProcessMemoryInfo(intArrayOf(Process.myPid())).firstOrNull()
            if (pidMem != null && pidMem.totalPss > 0) {
                appMemoryMb = pidMem.totalPss / 1024.0
            } else {
                val nativeHeapKb = Debug.getNativeHeapAllocatedSize() / 1024.0
                if (nativeHeapKb > 0) {
                    appMemoryMb = nativeHeapKb / 1024.0
                }
            }
        } catch (_: Exception) {
            appMemoryMb = null
        }

        // Probe /proc/stat honestly; Android 8+ SELinux restricts /proc/stat for unprivileged apps,
        // so return null instead of fabricating a synthetic CPU percentage.
        val cpuUsagePercent: Double? = readCpuUsagePercentOrNull()

        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val thermalCode: Int
        val thermalLabel: String
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            thermalCode = pm.currentThermalStatus
            thermalLabel = when (thermalCode) {
                PowerManager.THERMAL_STATUS_NONE -> "Normal (None)"
                PowerManager.THERMAL_STATUS_LIGHT -> "Light"
                PowerManager.THERMAL_STATUS_MODERATE -> "Moderate"
                PowerManager.THERMAL_STATUS_SEVERE -> "Severe (Throttling advised)"
                PowerManager.THERMAL_STATUS_CRITICAL -> "Critical (Heavy throttling)"
                PowerManager.THERMAL_STATUS_EMERGENCY -> "Emergency"
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "Shutdown imminent"
                else -> "Unknown ($thermalCode)"
            }
        } else {
            thermalCode = -1
            thermalLabel = "Unavailable (Android < 10)"
        }

        val batteryStatus = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batteryStatus?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryStatus?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val batteryPct = if (level >= 0 && scale > 0) (level * 100) / scale else -1
        val statusExtra = batteryStatus?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val isCharging = statusExtra == BatteryManager.BATTERY_STATUS_CHARGING ||
            statusExtra == BatteryManager.BATTERY_STATUS_FULL
        val tempTenths = batteryStatus?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
        val batteryTempC = if (tempTenths > 0) tempTenths / 10.0 else null

        val dataStat = StatFs(Environment.getDataDirectory().path)
        val internalFreeBytes = dataStat.availableBytes
        val internalTotalBytes = dataStat.totalBytes

        val nnapiSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1
        var vulkanLevel = -1
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val features = context.packageManager.systemAvailableFeatures
            for (f in features) {
                if (f.name == PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL) {
                    vulkanLevel = f.version
                    break
                }
            }
        }

        val appSupportDir = context.filesDir.parentFile
        val modelsSize = dirSize(File(context.filesDir, "whisper_models"))
        val packsSize = dirSize(File(context.filesDir, "translation_packs"))
        val cacheSize = dirSize(context.cacheDir)
        val totalAppDataSize = if (appSupportDir != null) dirSize(appSupportDir) else 0L

        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "osVersion" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            "sdkInt" to Build.VERSION.SDK_INT,
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "primaryAbi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"),
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "totalRamBytes" to memInfo.totalMem,
            "availableRamBytes" to memInfo.availMem,
            "lowMemory" to memInfo.lowMemory,
            "internalFreeBytes" to internalFreeBytes,
            "internalTotalBytes" to internalTotalBytes,
            "batteryPercent" to batteryPct,
            "isCharging" to isCharging,
            "batteryTempC" to batteryTempC,
            "thermalStatusCode" to thermalCode,
            "thermalStatusLabel" to thermalLabel,
            "nnapiAvailable" to nnapiSupported,
            "vulkanHardwareLevel" to vulkanLevel,
            "whisperModelsBytes" to modelsSize,
            "translationPacksBytes" to packsSize,
            "cacheBytes" to cacheSize,
            "appDataBytes" to totalAppDataSize,
            "appMemoryMb" to appMemoryMb,
            "cpuUsagePercent" to cpuUsagePercent
        )
    }

    private fun readCpuUsagePercentOrNull(): Double? {
        return try {
            val statFile = File("/proc/stat")
            if (!statFile.canRead()) return null
            val firstLine = statFile.bufferedReader().use { it.readLine() } ?: return null
            if (!firstLine.startsWith("cpu ")) return null
            val parts = firstLine.trim().split(Regex("\\s+")).drop(1)
            if (parts.size < 4) return null
            val values = parts.mapNotNull { it.toLongOrNull() }
            if (values.size < 4) return null
            val idle = values[3] + (values.getOrNull(4) ?: 0L)
            val total = values.sum()
            if (prevCpuTotal <= 0L) {
                prevCpuTotal = total
                prevCpuIdle = idle
                return null
            }
            val diffTotal = total - prevCpuTotal
            val diffIdle = idle - prevCpuIdle
            prevCpuTotal = total
            prevCpuIdle = idle
            if (diffTotal <= 0L) return null
            val usage = ((diffTotal - diffIdle).toDouble() / diffTotal.toDouble()) * 100.0
            usage.coerceIn(0.0, 100.0)
        } catch (_: Exception) {
            null
        }
    }

    private fun dirSize(dir: File?): Long {
        if (dir == null || !dir.exists()) return 0L
        if (dir.isFile) return dir.length()
        var total = 0L
        val children = dir.listFiles() ?: return 0L
        for (child in children) {
            total += if (child.isDirectory) dirSize(child) else child.length()
        }
        return total
    }
}
