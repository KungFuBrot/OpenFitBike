package io.github.kungfubrot.openfitbike

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Parcelable
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import kotlin.concurrent.thread

/**
 * Takes GPX files that another app shares or opens, and brings the app itself to the front. It has
 * nothing to show. Android starts it inside the other app's task, where a second [MainActivity]
 * would take the engine away from the first.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val isOld = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState != null || isOld) {
            // Brought back by Android. Its files were taken long ago.
            finish()
            return
        }
        val uris = urisOf(intent)
            // Only what the other app may hand out, no path into this app's own files.
            .filter { it.scheme == ContentResolver.SCHEME_CONTENT }
            .take(MOST_FILES)
        // The same as a tap on the icon, so a running app comes back as it was.
        packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
        // A file can come from the internet, which takes a while. Android lets the app read it only
        // until this screen ends.
        thread {
            val files = uris.map(::read).ifEmpty { listOf(mapOf("name" to "", "bytes" to null)) }
            runOnUiThread {
                AppEngine.receive(files)
                finish()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun urisOf(intent: Intent): List<Uri> = try {
        when (intent.action) {
            Intent.ACTION_SEND ->
                listOfNotNull(intent.getParcelableExtra<Parcelable>(Intent.EXTRA_STREAM) as? Uri)
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Parcelable>(Intent.EXTRA_STREAM)
                    .orEmpty()
                    .filterIsInstance<Uri>()
            else -> listOfNotNull(intent.data)
        }
    } catch (_: RuntimeException) {
        // Another app can put anything into an intent.
        emptyList()
    }

    /** The name of a file and its content, which is null when it cannot be read. */
    private fun read(uri: Uri): Map<String, Any?> {
        val name = try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (_: RuntimeException) {
            null
        }
        val bytes = try {
            contentResolver.openInputStream(uri)?.use(::readAll)
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            null
        }
        return mapOf("name" to (name ?: ""), "bytes" to bytes)
    }

    /** Null for a file that is far too large for a tour. */
    private fun readAll(input: InputStream): ByteArray? {
        val result = ByteArrayOutputStream()
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) return result.toByteArray()
            result.write(buffer, 0, count)
            if (result.size() > MOST_BYTES) return null
        }
    }

    private companion object {
        const val MOST_FILES = 50
        const val MOST_BYTES = 20 * 1024 * 1024
    }
}
