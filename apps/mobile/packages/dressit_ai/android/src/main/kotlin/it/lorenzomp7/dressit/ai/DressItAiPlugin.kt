package it.lorenzomp7.dressit.ai

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import com.google.mlkit.genai.prompt.GenerateContentRequest
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.java.GenerativeModelFutures
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.label.ImageLabeler
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * AI sul telefono per DressIt, dietro il canale `it.lorenzomp7.dressit/ai` (il lato Dart è lib/ai/ai_channel.dart).
 *
 * - `labelImage({bytes})`: le etichette ML Kit di una foto, come lista di `{label, confidence}`. Il modello
 *   è nell'APK: nessun download e nessuna rete per riconoscere la foto.
 * - `nanoStatus()`: lo stato di Gemini Nano, 0 non disponibile, 1 scaricabile, 2 in scaricamento, 3
 *   disponibile; -1 se la richiesta non riesce.
 * - `nanoGenerate({prompt})`: il testo scritto da Gemini Nano, solo se l'app Dart ha visto lo stato 3.
 *   Questo plugin non chiama MAI il download del modello: lo scarica Android da solo.
 *
 * Mai log di etichette, prompt o testi. Il Kotlin non si compila nel cloud (manca l'Android SDK): va provato
 * su un telefono vero.
 */
class DressItAiPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var labeler: ImageLabeler? = null
    private var generativeModel: GenerativeModelFutures? = null
    private var rawModel: GenerativeModel? = null
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { runnable -> mainHandler.post(runnable) }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        try {
            labeler?.close()
        } catch (_: Exception) {
            // Niente da chiudere o già chiuso.
        }
        labeler = null
        try {
            rawModel?.close()
        } catch (_: Exception) {
            // Niente da chiudere o già chiuso.
        }
        rawModel = null
        generativeModel = null
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "labelImage" -> labelImage(call, result)
            "nanoStatus" -> nanoStatus(result)
            "nanoGenerate" -> nanoGenerate(call, result)
            else -> result.notImplemented()
        }
    }

    /** Il riconoscitore si crea una volta sola e si chiude quando il motore Flutter si stacca. */
    private fun labelerClient(): ImageLabeler =
        labeler ?: ImageLabeling.getClient(
            ImageLabelerOptions.Builder().setConfidenceThreshold(CONFIDENCE_THRESHOLD).build(),
        ).also { labeler = it }

    private fun labelImage(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty()) {
            result.error("bad_args", "Foto mancante.", null)
            return
        }
        val client = try {
            labelerClient()
        } catch (error: Throwable) {
            result.error("label_failed", error.javaClass.simpleName, null)
            return
        }
        // La decodifica è pesante: va su un thread di lavoro; la risposta torna sempre sul thread principale.
        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = decodeScaled(bytes)
                if (bitmap == null) {
                    mainHandler.post { result.error("bad_image", "Foto non leggibile.", null) }
                    return@execute
                }
                val image = InputImage.fromBitmap(bitmap, 0)
                val decoded = bitmap
                client.process(image)
                    .addOnSuccessListener(mainExecutor) { labels ->
                        decoded.recycle()
                        result.success(labels.map { mapOf("label" to it.text, "confidence" to it.confidence.toDouble()) })
                    }
                    .addOnFailureListener(mainExecutor) { error ->
                        decoded.recycle()
                        result.error("label_failed", error.javaClass.simpleName, null)
                    }
            } catch (error: Throwable) {
                // Anche OutOfMemoryError: il lato Dart la tratta come «nessuna proposta».
                bitmap?.recycle()
                val name = error.javaClass.simpleName
                mainHandler.post { result.error("label_failed", name, null) }
            }
        }
    }

    /** Decodifica la foto con il lato lungo al più ~[MAX_SIDE] px (campionamento a potenze di 2). */
    private fun decodeScaled(bytes: ByteArray): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        var longSide = maxOf(bounds.outWidth, bounds.outHeight)
        while (longSide / 2 >= MAX_SIDE) {
            sample *= 2
            longSide /= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }

    private fun model(): GenerativeModelFutures =
        generativeModel ?: run {
            val raw = Generation.getClient()
            rawModel = raw
            GenerativeModelFutures.from(raw).also { generativeModel = it }
        }

    private fun nanoStatus(result: MethodChannel.Result) {
        try {
            val future = model().checkStatus()
            future.addListener(
                {
                    try {
                        result.success(future.get())
                    } catch (_: Exception) {
                        result.success(-1)
                    }
                },
                mainExecutor,
            )
        } catch (_: Exception) {
            result.success(-1)
        }
    }

    private fun nanoGenerate(call: MethodCall, result: MethodChannel.Result) {
        val prompt = call.argument<String>("prompt")
        if (prompt.isNullOrBlank()) {
            result.error("bad_args", "Testo mancante.", null)
            return
        }
        try {
            val request = GenerateContentRequest.Builder(TextPart(prompt)).build()
            val future = model().generateContent(request)
            future.addListener(
                {
                    try {
                        result.success(future.get().candidates.firstOrNull()?.text)
                    } catch (error: Exception) {
                        result.error("generate_failed", error.javaClass.simpleName, null)
                    }
                },
                mainExecutor,
            )
        } catch (error: Exception) {
            result.error("generate_failed", error.javaClass.simpleName, null)
        }
    }

    private companion object {
        const val CHANNEL = "it.lorenzomp7.dressit/ai"
        const val CONFIDENCE_THRESHOLD = 0.5f
        const val MAX_SIDE = 1024
    }
}
