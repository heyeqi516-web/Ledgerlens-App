package dev.sierror.ledger

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import com.k2fsa.sherpa.onnx.*
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Shared short-lived offline recognizer. PCM and intermediate text stay in memory. */
internal class Mandarin(private val context: Context, private val archive: SpeechArchive) {
    companion object {
        private const val sampleRate = 16000
    }
    private val microphone = Executors.newSingleThreadExecutor()
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private class Run {
        @Volatile var cancelled = false
        @Volatile var finish = false
        @Volatile var ended = false
        @Volatile var error: String? = null
        // At most 25 seconds of PCM, even on slow cold starts.
        val frames = ArrayBlockingQueue<FloatArray>(500)
    }
    private var current: Run? = null
    // Only the worker owns and closes native objects.
    private var model: OnlineRecognizer? = null
    private val release = Runnable {
        worker.execute { model?.release(); model = null }
    }

    private fun openModel(): OnlineRecognizer = archive.open { dir ->
        val config = OnlineRecognizerConfig(
            featConfig = FeatureConfig(sampleRate = sampleRate, featureDim = 80),
            modelConfig = OnlineModelConfig(
                transducer = OnlineTransducerModelConfig(
                    encoder = dir.resolve("encoder.int8.onnx").absolutePath,
                    decoder = dir.resolve("decoder.onnx").absolutePath,
                    joiner = dir.resolve("joiner.int8.onnx").absolutePath,
                ),
                tokens = dir.resolve("tokens.txt").absolutePath,
                // The pinned X-ASR export uses Zipformer2. Avoid loading
                // the entire encoder twice merely to infer the network type.
                modelType = "zipformer2",
                numThreads = 2,
            ),
            enableEndpoint = true,
            endpointConfig = EndpointConfig(
                rule1 = EndpointRule(false, 6.0f, 0.0f),
                rule2 = EndpointRule(true, 1.4f, 0.0f),
                rule3 = EndpointRule(false, 0.0f, 25.0f),
            )
        )
        OnlineRecognizer(null, config)
    }

    fun start(progress: (String) -> Unit, level: ((Double) -> Unit)?, done: (String?, String?) -> Unit) {
        cancel()
        main.removeCallbacks(release)
        val run = Run()
        current = run
        // Capture immediately. Waiting for the cold model would lose the
        // beginning of the sentence or make every first entry feel delayed.
        microphone.execute {
            try {
                record(run, level) { main.post { if (current === run) progress("") } }
            } catch (_: SecurityException) {
                run.error = "麦克风未开启"
            } catch (_: Exception) {
                run.error = "麦克风不可用，请重试"
            } finally {
                run.ended = true
            }
        }
        worker.execute {
            var result: String? = null
            var error: String? = null
            try {
                if (run.cancelled) return@execute
                val loaded = model ?: openModel().also { model = it }
                if (!run.cancelled) {
                    val stream = loaded.createStream()
                    try {
                        result = listen(loaded, stream, run, autoStop = level == null) { value ->
                            main.post { if (current === run) progress(value) }
                        }
                    } finally {
                        stream.release()
                    }
                }
            } catch (_: LinkageError) {
                error = "语音组件不可用"
            } catch (_: SecurityException) {
                error = "麦克风未开启"
            } catch (_: Exception) {
                error = "语音识别失败，请重试"
            } finally {
                run.finish = true
                main.post {
                    if (current === run) {
                        current = null
                        done(result, run.error ?: error)
                    }
                    if (current == null && !worker.isShutdown) {
                        main.removeCallbacks(release)
                        main.postDelayed(release, 20000)
                    }
                }
            }
        }
    }

    private fun record(run: Run, level: ((Double) -> Unit)?, ready: () -> Unit) {
        val channel = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val min = AudioRecord.getMinBufferSize(sampleRate, channel, encoding)
        check(min > 0)
        if (run.cancelled || run.finish) return
        // The activity's permission check may predate the worker being scheduled.
        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            run.error = "麦克风未开启"
            return
        }
        val recorder = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION,
            sampleRate, channel, encoding, maxOf(min, sampleRate * 2))
        try {
            check(recorder.state == AudioRecord.STATE_INITIALIZED)
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            ready()
            // 50 ms meter cadence. The bounded queue still holds 25 seconds.
            val frame = ShortArray(sampleRate / 20)
            var total = 0
            while (!run.cancelled && !run.finish && total < sampleRate * 25) {
                val size = recorder.read(frame, 0, frame.size, AudioRecord.READ_BLOCKING)
                check(size > 0)
                total += size
                val samples = FloatArray(size) { frame[it] / 32768.0f }
                if (level != null) {
                    var energy = 0.0
                    for (s in samples) energy += s * s
                    val volume = (kotlin.math.sqrt(energy / size) * 10.0).coerceIn(0.0, 1.0)
                    main.post { if (current === run && !run.finish) level(volume) }
                }
                check(run.frames.offer(samples))
            }
        } finally {
            runCatching { recorder.stop() }
            recorder.release()
        }
    }

    private fun listen(
        recognizer: OnlineRecognizer, stream: OnlineStream, run: Run, autoStop: Boolean, progress: (String) -> Unit
    ): String {
        var last = ""
        while (!run.cancelled && (!run.ended || run.frames.isNotEmpty())) {
            val frame = run.frames.poll(100, TimeUnit.MILLISECONDS) ?: continue
            stream.acceptWaveform(frame, sampleRate)
            while (!run.cancelled && recognizer.isReady(stream)) {
                recognizer.decode(stream)
                val partial = recognizer.getResult(stream).text.trim()
                if (last != partial) { last = partial; progress(partial) }
            }
            if (autoStop && !run.cancelled && recognizer.isEndpoint(stream)) break
        }
        run.finish = true
        if (run.cancelled || run.error != null) return ""
        // Flush the final digit even if Done was pressed without a pause.
        stream.acceptWaveform(FloatArray(17600), sampleRate)
        stream.inputFinished()
        while (!run.cancelled && recognizer.isReady(stream)) recognizer.decode(stream)
        return recognizer.getResult(stream).text.trim()
    }

    fun finish() { current?.finish = true }
    fun cancel() { current?.cancelled = true; current = null }
    fun unload() {
        cancel()
        main.removeCallbacks(release)
        release.run()
    }
    fun close() {
        unload()
        microphone.shutdown()
        worker.shutdown()
    }
}
