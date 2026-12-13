package com.aisubtitle.ai_subtitle_studio

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.provider.DocumentsContract
import androidx.annotation.NonNull
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val storageChannelName = "com.aisubtitle.ai_sub_mini/storage"
    private val hardwareChannelName = "com.aisubtitle.ai_sub_mini/hardware"
    private val serviceChannelName = "com.aisubtitle.ai_sub_mini/service"
    private val secureChannelName = "com.aisubtitle.ai_sub_mini/secure"
    private val serviceEventsChannelName = "com.aisubtitle.ai_sub_mini/service_events"

    private val requestCodePickDirectory = 9923
    private var pendingResult: MethodChannel.Result? = null
    private var serviceEventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // 1. Storage Channel (MediaStore + SAF + Cache Clean)
        MethodChannel(messenger, storageChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToPublicDownloads" -> {
                    val fileName = call.argument<String>("fileName") ?: "subtitles.srt"
                    val content = call.argument<String>("content") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                    try {
                        result.success(StorageService.saveToDownloads(applicationContext, fileName, content, mimeType))
                    } catch (e: Exception) {
                        result.error("STORAGE_ERROR", e.message, null)
                    }
                }
                "pickDirectory" -> {
                    if (pendingResult != null) {
                        result.error("BUSY", "Directory picker is already active", null)
                        return@setMethodCallHandler
                    }
                    pendingResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                        )
                    }
                    startActivityForResult(intent, requestCodePickDirectory)
                }
                "saveToCustomDirectory" -> {
                    val treeUriStr = call.argument<String>("treeUri")
                    val fileName = call.argument<String>("fileName") ?: "subtitles.srt"
                    val content = call.argument<String>("content") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                    if (treeUriStr == null) {
                        result.error("INVALID_URI", "Tree URI is required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(
                            StorageService.saveToCustomDirectory(
                                applicationContext,
                                treeUriStr,
                                fileName,
                                content,
                                mimeType
                            )
                        )
                    } catch (e: Exception) {
                        result.error("STORAGE_ERROR", e.message, null)
                    }
                }
                "checkDirectoryAccess" -> {
                    val treeUriStr = call.argument<String>("treeUri")
                    result.success(StorageService.checkDirectoryAccess(applicationContext, treeUriStr))
                }
                "clearTempCache" -> {
                    result.success(StorageService.clearTempCache(applicationContext))
                }
                else -> result.notImplemented()
            }
        }

        // 2. Hardware & Thermal Monitor Channel
        MethodChannel(messenger, hardwareChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "getHardwareDiagnostics" -> {
                    try {
                        result.success(HardwareMonitor.collectDiagnostics(applicationContext))
                    } catch (e: Exception) {
                        result.error("HARDWARE_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 3. Foreground Service Channel
        MethodChannel(messenger, serviceChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "startOrUpdate" -> {
                    val title = call.argument<String>("title") ?: "AI Subtitle Mini 2.0"
                    val stage = call.argument<String>("stage") ?: "Processing..."
                    val progress = call.argument<Int>("progress") ?: -1
                    try {
                        val intent = Intent(applicationContext, SubtitleForegroundService::class.java).apply {
                            action = SubtitleForegroundService.ACTION_START_OR_UPDATE
                            putExtra(SubtitleForegroundService.EXTRA_TITLE, title)
                            putExtra(SubtitleForegroundService.EXTRA_STAGE, stage)
                            putExtra(SubtitleForegroundService.EXTRA_PROGRESS, progress)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SERVICE_ERROR", e.message, null)
                    }
                }
                "stop" -> {
                    try {
                        val intent = Intent(applicationContext, SubtitleForegroundService::class.java).apply {
                            action = SubtitleForegroundService.ACTION_STOP
                        }
                        startService(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 4. Keystore-backed Secure Storage Channel
        MethodChannel(messenger, secureChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "writeSecret" -> {
                    val key = call.argument<String>("key")
                    val value = call.argument<String>("value")
                    if (key == null || value == null) {
                        result.error("INVALID_ARGS", "key and value required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        SecureStorageService.writeSecret(applicationContext, key, value)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SECURE_STORAGE_ERROR", e.message, null)
                    }
                }
                "readSecret" -> {
                    val key = call.argument<String>("key")
                    if (key == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    result.success(SecureStorageService.readSecret(applicationContext, key))
                }
                "deleteSecret" -> {
                    val key = call.argument<String>("key")
                    if (key != null) {
                        SecureStorageService.deleteSecret(applicationContext, key)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // 5. Notification Action EventChannel
        EventChannel(messenger, serviceEventsChannelName).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                serviceEventSink = events
                SubtitleForegroundService.onUserCancelRequested = {
                    runOnUiThread {
                        serviceEventSink?.success("cancel_requested")
                    }
                }
            }

            override fun onCancel(arguments: Any?) {
                SubtitleForegroundService.onUserCancelRequested = null
                serviceEventSink = null
            }
        })
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == requestCodePickDirectory) {
            val res = pendingResult
            pendingResult = null
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                val uri = data.data!!
                try {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    )
                } catch (_: Exception) {
                }

                val doc = DocumentFile.fromTreeUri(applicationContext, uri)
                val displayName = doc?.name ?: DocumentsContract.getTreeDocumentId(uri)
                res?.success(
                    mapOf(
                        "uri" to uri.toString(),
                        "displayName" to displayName
                    )
                )
            } else {
                res?.success(null)
            }
        }
    }
}
