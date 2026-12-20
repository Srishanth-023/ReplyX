package arm.sri.cbe

import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import java.util.Locale

/**
 * Makes on-device text-to-speech sound less robotic, with no network or third-party service:
 * picks the highest-quality installed offline voice, and speaks sentence by sentence with
 * short natural pauses instead of one flat run-on utterance.
 */
object TtsVoice {
    private const val TAG = "TtsVoice"
    private const val PAUSE_MS = 280L

    /** Language, best voice, rate and neutral pitch. Call once after the engine is ready. */
    fun configure(tts: TextToSpeech, rate: Float) {
        val locale = Locale.getDefault()
        val res = tts.setLanguage(locale)
        if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
            tts.setLanguage(Locale.US)
        }
        try {
            bestVoice(tts, tts.language ?: Locale.US)?.let { tts.voice = it }
        } catch (e: Exception) {
            AppLog.w(TAG, "could not select a better voice", e)
        }
        tts.setSpeechRate(rate)
        tts.setPitch(1.0f)
    }

    /** Highest-quality voice installed for [locale] that works without internet. */
    fun bestVoice(tts: TextToSpeech, locale: Locale): Voice? =
        tts.voices.orEmpty()
            .filter {
                it.locale.language == locale.language &&
                    !it.isNetworkConnectionRequired &&
                    !it.features.orEmpty().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
            }
            .maxWithOrNull(
                compareBy<Voice>(
                    { it.quality },
                    { it.locale.country == locale.country },
                    { -it.latency },
                ),
            )

    /** Splits into sentences so each gets its own intonation contour. */
    fun sentences(text: String): List<String> =
        text.replace(Regex("\\s+"), " ").trim()
            .split(Regex("(?<=[.!?…])\\s+"))
            .map { it.trim() }
            .filter { it.isNotEmpty() }

    /**
     * Queues every sentence with a short pause between them. Returns the utterance id of the
     * last item (listen for its onDone) or null if nothing could be queued.
     */
    fun speak(tts: TextToSpeech, text: String, baseId: String, params: Bundle?): String? {
        val parts = sentences(text)
        if (parts.isEmpty()) return null
        var lastId: String? = null
        parts.forEachIndexed { i, sentence ->
            val id = "${baseId}_$i"
            val mode = if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            if (tts.speak(sentence, mode, params, id) != TextToSpeech.SUCCESS) return null
            lastId = id
            if (i < parts.lastIndex) {
                tts.playSilentUtterance(PAUSE_MS, TextToSpeech.QUEUE_ADD, "${id}_gap")
            }
        }
        return lastId
    }
}
