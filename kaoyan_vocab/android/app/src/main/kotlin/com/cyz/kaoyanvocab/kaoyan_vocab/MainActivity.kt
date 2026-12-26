package com.cyz.kaoyanvocab.kaoyan_vocab

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : FlutterActivity() {
    companion object {
        private const val AUDIO_CHANNEL = "com.cyz.kaoyanvocab/audio"
    }

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val playToken = AtomicInteger(0)
    private var mediaPlayer: MediaPlayer? = null
    private var pendingCompletion: ((Boolean) -> Unit)? = null
    private var pendingTimeoutRunnable: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playPronunciation" -> {
                        val word = (call.argument<String>("word") ?: "").trim()
                        val accent = call.argument<String>("accent") ?: "en-US"
                        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                        val waitForCompletion = call.argument<Boolean>("waitForCompletion") ?: false
                        if (word.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        playPronunciationAsync(word, accent, rate, waitForCompletion, result)
                    }
                    "stop" -> {
                        playToken.incrementAndGet()
                        cancelPendingCompletion()
                        releasePlayer()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun cancelPendingCompletion() {
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
        val cb = pendingCompletion
        pendingCompletion = null
        cb?.invoke(false)
    }

    private fun playPronunciationAsync(
        word: String,
        accent: String,
        rate: Float,
        waitForCompletion: Boolean,
        result: MethodChannel.Result
    ) {
        val token = playToken.incrementAndGet()
        cancelPendingCompletion()
        releasePlayer()

        val replied = AtomicBoolean(false)
        fun replyOnce(value: Boolean) {
            if (replied.compareAndSet(false, true)) {
                mainHandler.post { result.success(value) }
            }
        }

        ioExecutor.execute {
            try {
                val cacheFile = resolveCachedAudio(word, accent)
                if (token != playToken.get()) {
                    replyOnce(false)
                    return@execute
                }
                if (cacheFile == null || !cacheFile.exists() || cacheFile.length() < 256L) {
                    replyOnce(false)
                    return@execute
                }
                mainHandler.post {
                    if (token != playToken.get()) {
                        replyOnce(false)
                        return@post
                    }
                    if (waitForCompletion) {
                        val started = startLocalFile(cacheFile, rate) { completed ->
                            replyOnce(completed)
                        }
                        if (!started) {
                            replyOnce(false)
                        }
                    } else {
                        val started = startLocalFile(cacheFile, rate, null)
                        replyOnce(started)
                    }
                }
            } catch (_: Throwable) {
                replyOnce(false)
            }
        }
    }

    private fun resolveCachedAudio(word: String, accent: String): File? {
        val dir = File(cacheDir, "tts_audio")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        val isChinese = accent.lowercase().startsWith("zh")
        val type = if (accent == "en-GB") 1 else 2
        val key = if (isChinese) {
            sha1("zh_$word")
        } else {
            sha1("${type}_${word.lowercase()}")
        }
        val target = File(dir, "$key.mp3")
        if (target.exists() && target.length() >= 256L) {
            return target
        }

        val encoded = URLEncoder.encode(word, "UTF-8").replace("+", "%20")
        val url = if (isChinese) {
            URL("https://dict.youdao.com/dictvoice?audio=$encoded&le=zh")
        } else {
            URL("https://dict.youdao.com/dictvoice?audio=$encoded&type=$type")
        }
        val conn = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = 5000
            readTimeout = 6000
            requestMethod = "GET"
            setRequestProperty("User-Agent", "Mozilla/5.0 (Android)")
            instanceFollowRedirects = true
        }
        try {
            if (conn.responseCode !in 200..299) {
                return null
            }
            val tmp = File(dir, "$key.tmp")
            conn.inputStream.use { input ->
                tmp.outputStream().use { output ->
                    input.copyTo(output)
                }
            }
            if (tmp.length() < 256L) {
                tmp.delete()
                return null
            }
            if (target.exists()) {
                target.delete()
            }
            tmp.renameTo(target)
            return target
        } finally {
            conn.disconnect()
        }
    }

    private fun startLocalFile(
        file: File,
        rate: Float,
        onDone: ((Boolean) -> Unit)?
    ): Boolean {
        return try {
            cancelPendingCompletion()
            releasePlayer()
            val player = MediaPlayer()
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            player.setDataSource(file.absolutePath)
            player.setVolume(1.0f, 1.0f)
            player.prepare()
            val speed = rate.coerceIn(0.5f, 2.0f)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                try {
                    if (kotlin.math.abs(speed - 1.0f) > 0.04f) {
                        player.playbackParams = player.playbackParams.setSpeed(speed)
                    }
                } catch (_: Throwable) {
                    // Some devices reject playbackParams; fall back to 1.0x seamlessly.
                }
            }
            if (onDone != null) {
                pendingCompletion = onDone
                val estMs = ((player.duration.coerceAtLeast(800) / speed) + 2500f)
                    .toLong()
                    .coerceIn(3000L, 25000L)
                val timeoutRunnable = Runnable {
                    if (mediaPlayer === player) {
                        releasePlayer()
                    }
                    val cb = pendingCompletion
                    pendingCompletion = null
                    pendingTimeoutRunnable = null
                    cb?.invoke(true)
                }
                pendingTimeoutRunnable = timeoutRunnable
                mainHandler.postDelayed(timeoutRunnable, estMs)
            }
            player.setOnCompletionListener { mp ->
                if (mediaPlayer === mp) {
                    mediaPlayer = null
                }
                try {
                    mp.release()
                } catch (_: Throwable) {
                }
                if (onDone != null && pendingCompletion === onDone) {
                    pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                    pendingTimeoutRunnable = null
                    pendingCompletion = null
                    onDone(true)
                }
            }
            player.setOnErrorListener { mp, _, _ ->
                if (mediaPlayer === mp) {
                    mediaPlayer = null
                }
                try {
                    mp.release()
                } catch (_: Throwable) {
                }
                if (onDone != null && pendingCompletion === onDone) {
                    pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                    pendingTimeoutRunnable = null
                    pendingCompletion = null
                    onDone(false)
                }
                true
            }
            mediaPlayer = player
            player.start()
            true
        } catch (_: Throwable) {
            cancelPendingCompletion()
            releasePlayer()
            false
        }
    }

    private fun releasePlayer() {
        val current = mediaPlayer
        mediaPlayer = null
        if (current != null) {
            try {
                if (current.isPlaying) {
                    current.stop()
                }
            } catch (_: Throwable) {
            }
            try {
                current.release()
            } catch (_: Throwable) {
            }
        }
    }

    private fun sha1(input: String): String {
        val digest = MessageDigest.getInstance("SHA-1").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    override fun onDestroy() {
        playToken.incrementAndGet()
        cancelPendingCompletion()
        releasePlayer()
        ioExecutor.shutdownNow()
        super.onDestroy()
    }
}
