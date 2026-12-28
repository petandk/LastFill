package app.lastfill.lastfill

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

/** Speech to text on this phone only. There is no online fallback on purpose. */
class VoiceInput(private val context: Context) {
    private var session: Session? = null

    private fun intent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)

    /** Answers yes, download (possible after downloading the language) or no. */
    fun check(language: String, done: (String) -> Unit) {
        if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(context)) {
            done("no")
            return
        }
        val probe = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        var answered = false
        fun answer(value: String) {
            if (answered) return
            answered = true
            probe.destroy()
            done(value)
        }
        probe.checkRecognitionSupport(intent(language), context.mainExecutor, object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) {
                fun has(list: List<String>) = list.any { it.replace('_', '-').take(2).equals(language.take(2), true) }
                answer(
                    when {
                        has(support.installedOnDeviceLanguages) -> "yes"
                        has(support.supportedOnDeviceLanguages) || has(support.pendingOnDeviceLanguages) -> "download"
                        else -> "no"
                    },
                )
            }

            override fun onError(error: Int) = answer("no")
        })
    }

    fun download(language: String) {
        SpeechRecognizer.createOnDeviceSpeechRecognizer(context).triggerModelDownload(intent(language))
    }

    /**
     * Listens until [stop]. Reports "partial" (the guess so far), "phrase" (final, after a short
     * pause; "pause" comes just before with the silence in ms) and "end" ("error" if it could not go on). Ends by itself after a minute of silence.
     */
    fun start(language: String, report: (String, String) -> Unit) {
        cancel()
        session = Session(language, report).also { it.begin() }
    }

    /** Finishes the phrase being spoken, then ends. */
    fun stop() {
        session?.finishSoon()
    }

    fun cancel() {
        session?.end("")
    }

    private inner class Session(private val language: String, private val report: (String, String) -> Unit) :
        RecognitionListener {
        private val handler = Handler(Looper.getMainLooper())
        private val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
        private var stopping = false
        private var failures = 0
        private var lastPartial = ""
        private var lastHeard = 0L // when words last arrived
        private var pause = 0L // silence before the current phrase

        fun begin() {
            recognizer.setRecognitionListener(this)
            expectSpeech()
            listen()
        }

        private fun listen() {
            lastPartial = ""
            recognizer.startListening(
                intent(language)
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    // The phone's own punctuation, where it has it
                    .putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
                    // One long session cut into phrases, where the phone supports it
                    .putExtra(
                        RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                        RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS,
                    )
                    .putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, SILENCE.toInt()),
            )
        }

        private fun again(delay: Long) {
            handler.removeCallbacksAndMessages(PAUSE)
            if (stopping) end("") else handler.postDelayed({ listen() }, AGAIN, delay)
        }

        /** A forgotten microphone must not stay open. */
        private fun expectSpeech() {
            handler.removeCallbacksAndMessages(QUIET)
            handler.postDelayed({ finishSoon() }, QUIET, SILENCE)
        }

        fun finishSoon() {
            if (stopping) return
            stopping = true
            handler.removeCallbacksAndMessages(AGAIN)
            recognizer.stopListening()
            handler.postDelayed({ end("") }, QUIET, 1500)
        }

        fun end(problem: String) {
            if (session !== this) return
            session = null
            handler.removeCallbacksAndMessages(null)
            recognizer.destroy()
            report("end", problem)
        }

        private fun best(results: Bundle?) =
            results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty().trim()

        private fun heardWords() {
            val now = SystemClock.elapsedRealtime()
            if (lastPartial.isEmpty()) pause = if (lastHeard == 0L) 0 else now - lastHeard
            lastHeard = now
        }

        private fun phrase(results: Bundle?) {
            handler.removeCallbacksAndMessages(PAUSE)
            val text = best(results)
            if (text.isNotEmpty() && lastPartial.isEmpty()) heardWords()
            lastPartial = ""
            if (text.isEmpty() || session !== this) return
            failures = 0
            if (!stopping) expectSpeech()
            report("pause", pause.toString())
            report("phrase", text)
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val text = best(partialResults)
            if (text.isEmpty() || text == lastPartial || session !== this) return
            heardWords()
            lastPartial = text
            if (stopping) return
            expectSpeech()
            report("partial", text)
            // If the guess stops changing and the phone doesn't close the phrase, close it
            handler.removeCallbacksAndMessages(PAUSE)
            handler.postDelayed({ recognizer.stopListening() }, PAUSE, 1800)
        }

        override fun onSegmentResults(segmentResults: Bundle) = phrase(segmentResults)

        override fun onEndOfSegmentedSession() = again(50)

        override fun onResults(results: Bundle?) {
            phrase(results)
            again(50)
        }

        override fun onError(error: Int) {
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> again(50)
                else -> if (stopping || ++failures <= 3) again(400) else end("error")
            }
        }

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    private companion object {
        const val SILENCE = 60_000L
        val PAUSE = Any()
        val QUIET = Any()
        val AGAIN = Any()
    }
}
