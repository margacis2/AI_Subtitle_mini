package com.aisubtitle.ai_subtitle_studio

import android.app.Activity
import android.content.Intent
import android.net.Uri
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
    private val mediaLibraryChannelName = "com.aisubtitle.ai_sub_mini/media_library"
    private val serviceEventsChannelName = "com.aisubtitle.ai_sub_mini/service_events"

    private val requestCodePickDirectory = 9923
    private val requestCodePickDocuments = 9924
    private var pendingResult: MethodChannel.Result? = null
    private var pendingDocResult: MethodChannel.Result? = null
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
                "openExternalUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("INVALID_URL", "URL is empty", null)
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_URL_ERROR", e.message, null)
                        }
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

        // 5. Media Library & SAF File Browser Channel
        MethodChannel(messenger, mediaLibraryChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "queryMediaStore" -> {
                    val filterType = call.argument<String>("filterType") ?: "all"
                    val limit = call.argument<Int>("limit") ?: 250
                    Thread {
                        try {
                            val items = MediaLibraryService.queryMediaStore(applicationContext, filterType, limit)
                            runOnUiThread { result.success(items) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("MEDIA_QUERY_ERROR", e.message, null) }
                        }
                    }.start()
                }
                "getVideoThumbnail" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val path = MediaLibraryService.getVideoThumbnail(applicationContext, uri)
                        runOnUiThread { result.success(path) }
                    }.start()
                }
                "pickDocuments" -> {
                    if (pendingDocResult != null) {
                        result.error("BUSY", "Document picker is already active", null)
                        return@setMethodCallHandler
                    }
                    pendingDocResult = result
                    val allowMultiple = call.argument<Boolean>("allowMultiple") ?: true
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf("video/*", "audio/*", "text/*", "application/x-subrip", "application/octet-stream")
                        )
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                        )
                    }
                    startActivityForResult(intent, requestCodePickDocuments)
                }
                "listFolderContents" -> {
                    val treeUri = call.argument<String>("treeUri")
                    if (treeUri == null) {
                        result.error("INVALID_URI", "treeUri is required", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val items = MediaLibraryService.listFolderContents(applicationContext, treeUri)
                            runOnUiThread { result.success(items) }
                        } catch (se: SecurityException) {
                            runOnUiThread { result.error("PERMISSION_REVOKED", se.message, null) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("FOLDER_LIST_ERROR", e.message, null) }
                        }
                    }.start()
                }
                "materializeUriToCache" -> {
                    val uri = call.argument<String>("uri")
                    val name = call.argument<String>("fileName")
                    if (uri == null) {
                        result.error("INVALID_URI", "uri is required", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val path = MediaLibraryService.materializeUriToCache(applicationContext, uri, name)
                            runOnUiThread { result.success(path) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("MATERIALIZE_ERROR", e.message, null) }
                        }
                    }.start()
                }
                "readTextFromUri" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) {
                        result.error("INVALID_URI", "uri is required", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val text = MediaLibraryService.readTextFromUri(applicationContext, uri)
                            runOnUiThread { result.success(text) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("READ_URI_ERROR", e.message, null) }
                        }
                    }.start()
                }
                "checkUriReadable" -> {
                    val uri = call.argument<String>("uri")
                    if (uri == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    result.success(MediaLibraryService.checkUriReadable(applicationContext, uri))
                }
                else -> result.notImplemented()
            }
        }

        // 6. Notification Action EventChannel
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
        } else if (requestCode == requestCodePickDocuments) {
            val res = pendingDocResult
            pendingDocResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val uris = mutableListOf<Uri>()
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i).uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }

                val out = mutableListOf<Map<String, Any?>>()
                for (u in uris) {
                    try {
                        contentResolver.takePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    } catch (_: Exception) {
                    }
                    out.add(MediaLibraryService.inspectDocumentUri(applicationContext, u.toString()))
                }
                res?.success(out)
            } else {
                res?.success(emptyList<Map<String, Any?>>())
            }
        }
    }
}
