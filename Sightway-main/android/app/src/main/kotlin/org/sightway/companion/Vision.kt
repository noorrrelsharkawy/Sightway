package org.sightway.companion

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.nio.FloatBuffer
import kotlin.math.roundToInt

// Calls, including close, are serialized on a dedicated worker.
internal class Vision {
    private var session: OrtSession? = null
    private val edge = 320
    private val plane = edge * edge

    fun detect(assets: AssetManager, jpeg: ByteArray): FloatArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, bounds)
        require(bounds.outMimeType == "image/jpeg" && bounds.outWidth in 1..1920 && bounds.outHeight in 1..1920)
        val image = requireNotNull(BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size))
        val scale = edge.toFloat() / maxOf(image.width, image.height)
        val w = (image.width * scale).roundToInt().coerceIn(1, edge)
        val h = (image.height * scale).roundToInt().coerceIn(1, edge)
        val pixels = IntArray(w * h)
        try {
            val resized = Bitmap.createScaledBitmap(image, w, h, true)
            try { resized.getPixels(pixels, 0, w, 0, 0, w, h) }
            finally { if (resized !== image) resized.recycle() }
        } finally { image.recycle() }

        val left = (edge - w) / 2
        val top = (edge - h) / 2
        val input = FloatArray(3 * plane) { 114f / 255f }
        for (y in 0 until h) for (x in 0 until w) {
            val rgb = pixels[y * w + x]
            val i = (top + y) * edge + left + x
            input[i] = ((rgb shr 16) and 255) / 255f
            input[plane + i] = ((rgb shr 8) and 255) / 255f
            input[2 * plane + i] = (rgb and 255) / 255f
        }
        val env = OrtEnvironment.getEnvironment()
        val runtime = session ?: OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(2)
            val bytes = assets.open("flutter_assets/assets/models/yolo26n-320.onnx").use { it.readBytes() }
            env.createSession(bytes, options).also { session = it }
        }
        OnnxTensor.createTensor(env, FloatBuffer.wrap(input), longArrayOf(1, 3, 320, 320)).use { x ->
            runtime.run(mapOf("images" to x)).use { result ->
                val tensor = result.get("output0").get() as OnnxTensor
                check(tensor.info.shape.contentEquals(longArrayOf(1, 300, 6)))
                val output = FloatArray(1800)
                tensor.floatBuffer.get(output)
                for (i in output.indices step 6) {
                    output[i] = (output[i] - left) / w
                    output[i+1] = (output[i+1] - top) / h
                    output[i+2] = (output[i+2] - left) / w
                    output[i+3] = (output[i+3] - top) / h
                }
                return output
            }
        }
    }

    fun close() { session?.close(); session = null }
}
