package com.aisubtitle.ai_subtitle_studio

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.documentfile.provider.DocumentFile
import java.io.File
import java.io.FileOutputStream

object StorageService {

    fun saveToDownloads(context: Context, fileName: String, content: String, mimeType: String): String {
        val bytes = content.toByteArray(Charsets.UTF_8)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "Download/AI Subtitles/")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }

            val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = resolver.insert(collection, values)
                ?: throw IllegalStateException("Could not insert file into MediaStore Downloads")

            val outStream = resolver.openOutputStream(uri)
                ?: throw IllegalStateException("Could not open MediaStore output stream")
            outStream.use { os ->
                os.write(bytes)
                os.flush()
            }

            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)

            return "/storage/emulated/0/Download/AI Subtitles/$fileName"
        } else {
            val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val aiSubDir = File(downloadsDir, "AI Subtitles")
            if (!aiSubDir.exists() && !aiSubDir.mkdirs()) {
                throw IllegalStateException("Unable to create Downloads/AI Subtitles directory")
            }
            val targetFile = File(aiSubDir, fileName)
            FileOutputStream(targetFile).use { fos ->
                fos.write(bytes)
                fos.flush()
            }
            if (!targetFile.exists() || targetFile.length() != bytes.size.toLong()) {
                throw IllegalStateException("Export verification failed for ${targetFile.absolutePath}")
            }
            return targetFile.absolutePath
        }
    }

    fun saveToCustomDirectory(
        context: Context,
        treeUriStr: String,
        fileName: String,
        content: String,
        mimeType: String
    ): String {
        val treeUri = Uri.parse(treeUriStr)
        val pickedDir = DocumentFile.fromTreeUri(context, treeUri)
        if (pickedDir == null || !pickedDir.canWrite()) {
            throw SecurityException("Cannot write to selected directory")
        }

        val existing = pickedDir.findFile(fileName)
        existing?.delete()

        val docFile = pickedDir.createFile(mimeType, fileName)
            ?: throw IllegalStateException("Failed to create document in selected folder")

        val bytes = content.toByteArray(Charsets.UTF_8)
        val outStream = context.contentResolver.openOutputStream(docFile.uri)
            ?: throw IllegalStateException("Failed to open output stream for ${docFile.uri}")
        outStream.use { os ->
            os.write(bytes)
            os.flush()
        }
        return docFile.uri.toString()
    }

    fun checkDirectoryAccess(context: Context, treeUriStr: String?): Boolean {
        if (treeUriStr.isNullOrEmpty()) return false
        return try {
            val doc = DocumentFile.fromTreeUri(context, Uri.parse(treeUriStr))
            doc != null && doc.canWrite()
        } catch (_: Exception) {
            false
        }
    }

    fun clearTempCache(context: Context): Long {
        var freed = 0L
        val cache = context.cacheDir
        cache.listFiles()?.forEach { f ->
            if (f.name.startsWith("whisper_chunks_") || f.name.endsWith("_16k.wav")) {
                freed += deleteRecursive(f)
            }
        }
        return freed
    }

    private fun deleteRecursive(file: File): Long {
        var bytes = 0L
        if (file.isDirectory) {
            file.listFiles()?.forEach { child ->
                bytes += deleteRecursive(child)
            }
        } else {
            bytes += file.length()
        }
        file.delete()
        return bytes
    }
}
