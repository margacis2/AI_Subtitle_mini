package com.aisubtitle.ai_subtitle_studio

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Size
import androidx.documentfile.provider.DocumentFile
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest

object MediaLibraryService {

    private val subtitleExtensions = setOf("srt", "vtt", "ass", "ssa", "txt")
    private val videoExtensions = setOf("mp4", "mkv", "mov", "avi", "webm", "m4v", "3gp")
    private val audioExtensions = setOf("mp3", "wav", "m4a", "aac", "flac", "ogg", "opus", "wma")

    fun queryMediaStore(context: Context, filterType: String, limit: Int = 250): List<Map<String, Any?>> {
        val results = mutableListOf<Map<String, Any?>>()
        if (filterType == "all" || filterType == "video") {
            results.addAll(queryVideos(context, limit))
        }
        if (filterType == "all" || filterType == "audio") {
            results.addAll(queryAudio(context, limit))
        }
        return results
    }

    private fun queryVideos(context: Context, limit: Int): List<Map<String, Any?>> {
        val items = mutableListOf<Map<String, Any?>>()
        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        }
        val projection = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.MIME_TYPE,
            MediaStore.Video.Media.DURATION,
            MediaStore.Video.Media.SIZE,
            MediaStore.Video.Media.DATE_MODIFIED,
            MediaStore.Video.Media.WIDTH,
            MediaStore.Video.Media.HEIGHT,
            MediaStore.Video.Media.BUCKET_DISPLAY_NAME
        )
        val sortOrder = "${MediaStore.Video.Media.DATE_MODIFIED} DESC"

        try {
            context.contentResolver.query(collection, projection, null, null, sortOrder)?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
                val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DISPLAY_NAME)
                val mimeCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.MIME_TYPE)
                val durCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DURATION)
                val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.SIZE)
                val dateCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATE_MODIFIED)
                val widthCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.WIDTH)
                val heightCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.HEIGHT)
                val bucketCol = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.BUCKET_DISPLAY_NAME)

                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val id = cursor.getLong(idCol)
                    val uri = ContentUris.withAppendedId(collection, id)
                    val size = cursor.getLong(sizeCol)
                    if (size <= 0) continue

                    items.add(
                        mapOf(
                            "uri" to uri.toString(),
                            "name" to (cursor.getString(nameCol) ?: "video_$id.mp4"),
                            "mediaType" to "video",
                            "mimeType" to cursor.getString(mimeCol),
                            "durationMs" to cursor.getLong(durCol),
                            "sizeBytes" to size,
                            "modifiedMs" to (cursor.getLong(dateCol) * 1000L),
                            "width" to cursor.getInt(widthCol),
                            "height" to cursor.getInt(heightCol),
                            "folderName" to (cursor.getString(bucketCol) ?: "Videos")
                        )
                    )
                    count++
                }
            }
        } catch (_: SecurityException) {
            // Permission not granted yet; return empty list cleanly
        } catch (_: Exception) {
        }
        return items
    }

    private fun queryAudio(context: Context, limit: Int): List<Map<String, Any?>> {
        val items = mutableListOf<Map<String, Any?>>()
        val collection = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.MIME_TYPE,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DATE_MODIFIED,
            MediaStore.Audio.Media.ALBUM
        )
        val sortOrder = "${MediaStore.Audio.Media.DATE_MODIFIED} DESC"

        try {
            context.contentResolver.query(collection, projection, null, null, sortOrder)?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                val mimeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.MIME_TYPE)
                val durCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
                val dateCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_MODIFIED)
                val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)

                var count = 0
                while (cursor.moveToNext() && count < limit) {
                    val id = cursor.getLong(idCol)
                    val uri = ContentUris.withAppendedId(collection, id)
                    val size = cursor.getLong(sizeCol)
                    if (size <= 0) continue

                    items.add(
                        mapOf(
                            "uri" to uri.toString(),
                            "name" to (cursor.getString(nameCol) ?: "audio_$id"),
                            "mediaType" to "audio",
                            "mimeType" to cursor.getString(mimeCol),
                            "durationMs" to cursor.getLong(durCol),
                            "sizeBytes" to size,
                            "modifiedMs" to (cursor.getLong(dateCol) * 1000L),
                            "folderName" to (cursor.getString(albumCol) ?: "Audio")
                        )
                    )
                    count++
                }
            }
        } catch (_: SecurityException) {
        } catch (_: Exception) {
        }
        return items
    }

    fun getVideoThumbnail(context: Context, uriStr: String): String? {
        return try {
            val thumbsDir = File(context.cacheDir, "thumbs")
            if (!thumbsDir.exists()) thumbsDir.mkdirs()
            val hash = sha1Short(uriStr)
            val outFile = File(thumbsDir, "$hash.jpg")
            if (outFile.exists() && outFile.length() > 100) {
                return outFile.absolutePath
            }

            val uri = Uri.parse(uriStr)
            val bitmap: Bitmap? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                context.contentResolver.loadThumbnail(uri, Size(320, 180), null)
            } else {
                val id = ContentUris.parseId(uri)
                @Suppress("DEPRECATION")
                MediaStore.Video.Thumbnails.getThumbnail(
                    context.contentResolver,
                    id,
                    MediaStore.Video.Thumbnails.MINI_KIND,
                    null
                )
            }

            if (bitmap != null) {
                FileOutputStream(outFile).use { fos ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 82, fos)
                    fos.flush()
                }
                bitmap.recycle()
                if (outFile.exists()) outFile.absolutePath else null
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun listFolderContents(context: Context, treeUriStr: String): List<Map<String, Any?>> {
        val treeUri = Uri.parse(treeUriStr)
        val root = DocumentFile.fromTreeUri(context, treeUri)
            ?: throw SecurityException("Folder URI is invalid or inaccessible")
        if (!root.exists() || !root.canRead()) {
            throw SecurityException("Folder permission revoked or folder no longer exists")
        }

        val items = mutableListOf<Map<String, Any?>>()
        val children = root.listFiles()
        for (doc in children) {
            val name = doc.name ?: continue
            if (name.startsWith(".")) continue
            if (doc.isDirectory) {
                items.add(
                    mapOf(
                        "uri" to doc.uri.toString(),
                        "name" to name,
                        "mediaType" to "folder",
                        "mimeType" to "vnd.android.document/directory",
                        "sizeBytes" to 0L,
                        "modifiedMs" to doc.lastModified(),
                        "isDirectory" to true
                    )
                )
                continue
            }

            val ext = name.substringAfterLast('.', "").lowercase()
            val mime = doc.type ?: ""
            val mediaType = when {
                mime.startsWith("video/") || videoExtensions.contains(ext) -> "video"
                mime.startsWith("audio/") || audioExtensions.contains(ext) -> "audio"
                subtitleExtensions.contains(ext) -> "subtitle"
                else -> null
            } ?: continue

            items.add(
                mapOf(
                    "uri" to doc.uri.toString(),
                    "name" to name,
                    "mediaType" to mediaType,
                    "mimeType" to (mime.ifEmpty { guessMime(ext) }),
                    "sizeBytes" to doc.length(),
                    "modifiedMs" to doc.lastModified(),
                    "isDirectory" to false
                )
            )
        }
        return items
    }

    fun inspectDocumentUri(context: Context, uriStr: String): Map<String, Any?> {
        val uri = Uri.parse(uriStr)
        var name = "unknown"
        var size = 0L
        val mime = context.contentResolver.getType(uri)
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (nameIdx >= 0) name = cursor.getString(nameIdx) ?: name
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) size = cursor.getLong(sizeIdx)
                }
            }
        } catch (_: Exception) {
        }

        val ext = name.substringAfterLast('.', "").lowercase()
        val mediaType = when {
            mime?.startsWith("video/") == true || videoExtensions.contains(ext) -> "video"
            mime?.startsWith("audio/") == true || audioExtensions.contains(ext) -> "audio"
            subtitleExtensions.contains(ext) -> "subtitle"
            else -> "document"
        }

        return mapOf(
            "uri" to uriStr,
            "name" to name,
            "mediaType" to mediaType,
            "mimeType" to (mime ?: guessMime(ext)),
            "sizeBytes" to size,
            "modifiedMs" to System.currentTimeMillis()
        )
    }

    fun materializeUriToCache(context: Context, uriStr: String, preferredName: String?): String {
        val uri = Uri.parse(uriStr)
        if (uri.scheme == "file" && uri.path != null) {
            return uri.path!!
        }

        val meta = inspectDocumentUri(context, uriStr)
        val metaName = (meta["name"] as? String).orEmpty()
        val metaExt = metaName.substringAfterLast('.', "").takeIf {
            it.isNotEmpty() && metaName.contains('.') && it.length <= 6
        }
        var rawName = preferredName?.takeIf { it.isNotBlank() } ?: metaName.ifBlank { "media_input" }
        if (!rawName.contains('.') && metaExt != null) {
            rawName = "$rawName.$metaExt"
        }
        val safeName = rawName.replace(Regex("[^a-zA-Z0-9._\\-]"), "_")
        val importDir = File(context.cacheDir, "imported_media")
        if (!importDir.exists()) importDir.mkdirs()

        val hash = sha1Short(uriStr)
        val targetFile = File(importDir, "${hash}_$safeName")
        val expectedSize = (meta["sizeBytes"] as? Long) ?: 0L
        if (targetFile.exists() && targetFile.length() > 0 && (expectedSize <= 0 || targetFile.length() == expectedSize)) {
            return targetFile.absolutePath
        }

        val input = context.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Cannot open content URI: $uriStr")
        input.use { ins ->
            FileOutputStream(targetFile).use { outs ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val read = ins.read(buffer)
                    if (read <= 0) break
                    outs.write(buffer, 0, read)
                }
                outs.flush()
            }
        }
        if (!targetFile.exists() || targetFile.length() <= 0) {
            throw IllegalStateException("Copied media file is empty for URI: $uriStr")
        }
        return targetFile.absolutePath
    }

    fun readTextFromUri(context: Context, uriStr: String): String {
        val uri = Uri.parse(uriStr)
        if (uri.scheme == "file" && uri.path != null) {
            return File(uri.path!!).readText(Charsets.UTF_8)
        }
        val input = context.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Cannot read document URI: $uriStr")
        return input.bufferedReader(Charsets.UTF_8).use { it.readText() }
    }

    fun checkUriReadable(context: Context, uriStr: String): Boolean {
        return try {
            val uri = Uri.parse(uriStr)
            if (uri.scheme == "file" && uri.path != null) {
                return File(uri.path!!).canRead()
            }
            // Prefer testing an actual stream/AFD first: MediaStore URIs frequently
            // return false on DocumentFile.canRead() even when fully readable.
            try {
                context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { return true }
            } catch (_: Exception) {
            }
            try {
                context.contentResolver.openInputStream(uri)?.use { return true }
            } catch (_: Exception) {
            }
            val doc = DocumentFile.fromSingleUri(context, uri)
            doc != null && doc.exists() && doc.canRead()
        } catch (_: Exception) {
            false
        }
    }

    private fun guessMime(ext: String): String {
        return when (ext) {
            "srt" -> "application/x-subrip"
            "vtt" -> "text/vtt"
            "ass", "ssa" -> "text/x-ssa"
            "txt" -> "text/plain"
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "mp3" -> "audio/mpeg"
            "wav" -> "audio/wav"
            else -> "application/octet-stream"
        }
    }

    private fun sha1Short(input: String): String {
        val bytes = MessageDigest.getInstance("SHA-1").digest(input.toByteArray())
        return bytes.take(8).joinToString("") { "%02x".format(it) }
    }
}
