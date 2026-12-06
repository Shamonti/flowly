package com.example.flowly

import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // On-device text-to-speech for step announcements; nothing leaves the phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "flowly/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        if (tts == null) {
                            // First call: speak once the engine finishes binding.
                            tts = TextToSpeech(this) { status ->
                                ttsReady = status == TextToSpeech.SUCCESS
                                if (ttsReady) speakNow(text)
                            }
                        } else if (ttsReady) {
                            speakNow(text)
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        tts?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun speakNow(text: String) {
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "flowly-step")
    }

    override fun onDestroy() {
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
