package bid.stephen.aitutor

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaDataSource
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel.Result

internal class DeviceAudio(private val activity: Activity) {
    private val handler = Handler(Looper.getMainLooper())
    private val locales = setOf("zh-HK", "zh-CN", "en-US")
    private val micCode = 3401
    private var permissionReply: Result? = null
    private var recognition: SpeechRecognizer? = null
    private var speechReply: Result? = null
    private val timeout = Runnable { finishSpeech("") }
    private var voiceReady = false
    private var voiceGeneration = 0
    private var speaker: TextToSpeech? = null
    private var player: MediaPlayer? = null
    private var playReply: Result? = null

    fun handle(call: MethodCall, reply: Result) {
        when (call.method) {
            "available" -> checkAvailability(call.arguments as? String, reply)
            "listen" -> listen(call.argument("locale"), call.argument<Int>("millis") ?: 0, reply)
            "stop" -> { recognition?.stopListening(); reply.success(null) }
            "cancel" -> { finishSpeech(""); reply.success(null) }
            "speak" -> speak(call.argument("locale"), call.argument("text"), reply)
            "stopSpeaking" -> { stopSpeaking(); reply.success(null) }
            "playWave" -> {
                val args = call.arguments as? Map<*, *>
                val bytes = args?.get("bytes") as? ByteArray ?: call.arguments as? ByteArray
                playWave(bytes, (args?.get("rate") as? Number)?.toFloat() ?: 1f, reply)
            }
            "stopWave" -> { finishPlayback(true); reply.success(null) }
            else -> reply.notImplemented()
        }
    }

    private fun onDeviceAvailable() =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun permitted() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun checkAvailability(locale: String?, reply: Result) {
        if (locale !in locales || !onDeviceAvailable() || permissionReply != null) {
            reply.success(false)
        } else if (permitted()) {
            reply.success(true)
        } else {
            permissionReply = reply
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), micCode)
        }
    }

    fun permissionResult(code: Int) {
        if (code != micCode) return
        val reply = permissionReply
        permissionReply = null
        reply?.success(permitted())
    }

    private fun listen(locale: String?, millis: Int, reply: Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            locale !in locales || millis < 1 || speechReply != null ||
            !onDeviceAvailable() || !permitted()
        ) {
            reply.success("")
            return
        }
        speechReply = reply
        try {
            val current = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            recognition = current
            current.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(results: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onError(error: Int) {
                    if (recognition === current) finishSpeech("")
                }
                override fun onResults(results: Bundle?) {
                    if (recognition !== current) return
                    val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    finishSpeech(text.orEmpty())
                }
            })
            val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            handler.postDelayed(timeout, millis.coerceAtMost(10_000).toLong())
            current.startListening(request)
        } catch (_: RuntimeException) {
            finishSpeech("")
        }
    }

    private fun finishSpeech(text: String) {
        handler.removeCallbacks(timeout)
        val reply = speechReply
        val current = recognition
        speechReply = null
        recognition = null
        current?.cancel()
        current?.destroy()
        reply?.success(text.take(500))
    }

    private fun speak(locale: String?, text: String?, reply: Result) {
        if ((locale !in locales && locale != "en-GB") || text.isNullOrBlank() || text.length > 4000) {
            reply.success(false)
            return
        }
        if (speaker == null) {
            val generation = ++voiceGeneration
            speaker = TextToSpeech(activity.applicationContext) { status ->
                handler.post {
                    voiceReady = status == TextToSpeech.SUCCESS
                    reply.success(generation == voiceGeneration && voiceReady && readText(locale, text))
                }
            }
        } else {
            reply.success(voiceReady && readText(locale, text))
        }
    }

    private fun readText(locale: String?, text: String): Boolean {
        val engine = speaker ?: return false
        val voice = engine.voices?.firstOrNull {
            !it.isNetworkConnectionRequired && it.locale.toLanguageTag().equals(locale, ignoreCase = true)
        } ?: return false
        if (engine.setVoice(voice) != TextToSpeech.SUCCESS) return false
        return engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "guidance") == TextToSpeech.SUCCESS
    }

    private fun playWave(bytes: ByteArray?, rate: Float, reply: Result) {
        finishPlayback(true)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || bytes == null || bytes.isEmpty()) {
            reply.success(false)
            return
        }
        playReply = reply
        try {
            val media = MediaPlayer()
            player = media
            media.setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
            )
            media.setDataSource(object : MediaDataSource() {
                override fun getSize(): Long = bytes.size.toLong()
                override fun close() {}
                override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                    if (position >= bytes.size) return -1
                    val start = position.toInt()
                    val length = minOf(size, bytes.size - start)
                    bytes.copyInto(buffer, offset, start, start + length)
                    return length
                }
            })
            media.setOnPreparedListener {
                if (player === it) {
                    try {
                        if (rate != 1f) it.playbackParams = it.playbackParams.setSpeed(rate)
                        it.start()
                    } catch (_: Exception) {
                        finishPlayback(false)
                    }
                }
            }
            media.setOnCompletionListener { if (player === it) finishPlayback(true) }
            media.setOnErrorListener { current, _, _ ->
                if (player === current) finishPlayback(false)
                true
            }
            media.prepareAsync()
        } catch (_: Exception) {
            finishPlayback(false)
        }
    }

    private fun finishPlayback(success: Boolean) {
        player?.release()
        player = null
        playReply?.success(success)
        playReply = null
    }

    fun stopAll() {
        finishSpeech("")
        stopSpeaking()
        finishPlayback(true)
    }

    private fun stopSpeaking() {
        voiceGeneration++
        speaker?.stop()
    }

    fun close() {
        stopAll()
        speaker?.shutdown()
        speaker = null
        permissionReply?.success(false)
        permissionReply = null
    }
}
