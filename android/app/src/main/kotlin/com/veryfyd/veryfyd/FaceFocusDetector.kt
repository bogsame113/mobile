package com.veryfyd.veryfyd

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.FaceDetector

/**
 * Finds the largest face in a picture file with the framework's own
 * [FaceDetector], so no library is bundled and nothing leaves the phone.
 */
object FaceFocusDetector {
    private const val MAX_SIDE = 1024
    private const val MAX_FACES = 4

    /**
     * The face as `centerX`, `centerY` and `faceWidth` (fractions of the picture,
     * from its top left) and `imageAspect` (width over height); null when there
     * is none. Throws when the picture cannot be read.
     */
    fun detect(path: String): Map<String, Double>? {
        val bitmap = decode(path) ?: throw IllegalArgumentException("Unreadable picture")
        try {
            val detector = FaceDetector(bitmap.width, bitmap.height, MAX_FACES)
            val faces = arrayOfNulls<FaceDetector.Face>(MAX_FACES)
            val count = detector.findFaces(bitmap, faces)
            val face = faces.take(count).filterNotNull().maxByOrNull { it.eyesDistance() }
                ?: return null

            val width = bitmap.width.toDouble()
            val height = bitmap.height.toDouble()
            val eyes = face.eyesDistance().toDouble()
            val middle = android.graphics.PointF().also { face.getMidPoint(it) }
            // The mid point sits between the eyes; the middle of the face is a little lower,
            // and the face is about 2.4 times as wide as the eyes are apart.
            return mapOf(
                "centerX" to middle.x / width,
                "centerY" to (middle.y + eyes * 0.3) / height,
                "faceWidth" to (eyes * 2.4) / width,
                "imageAspect" to width / height,
            )
        } finally {
            bitmap.recycle()
        }
    }

    /**
     * Every face in an upright grayscale frame (one byte per pixel, rows packed),
     * as `[left, top, width, height]` fractions from its top left. Throws when the
     * frame does not match its size.
     */
    fun detectFrame(pixels: ByteArray, width: Int, height: Int): List<List<Double>> {
        require(width >= 2 && height >= 1 && pixels.size >= width * height) { "Bad frame" }
        // FaceDetector needs an even width and a 565 picture.
        val evenWidth = width - width % 2
        val colors = IntArray(evenWidth * height)
        for (y in 0 until height) {
            for (x in 0 until evenWidth) {
                val v = pixels[y * width + x].toInt() and 0xFF
                colors[y * evenWidth + x] = (0xFF shl 24) or (v shl 16) or (v shl 8) or v
            }
        }
        val bitmap = Bitmap.createBitmap(colors, evenWidth, height, Bitmap.Config.RGB_565)
        try {
            val faces = arrayOfNulls<FaceDetector.Face>(MAX_FACES)
            val count = FaceDetector(evenWidth, height, MAX_FACES).findFaces(bitmap, faces)
            val frameWidth = evenWidth.toDouble()
            val frameHeight = height.toDouble()
            val middle = android.graphics.PointF()
            return faces.take(count).filterNotNull().map { face ->
                face.getMidPoint(middle)
                val eyes = face.eyesDistance().toDouble()
                // The same face shape as detect(): 2.4 eye distances wide, its middle
                // 0.3 eye distances below the eyes, and a little taller than wide.
                val faceWidth = eyes * 2.4
                val faceHeight = faceWidth * 1.2
                listOf(
                    (middle.x - faceWidth / 2) / frameWidth,
                    (middle.y + eyes * 0.3 - faceHeight / 2) / frameHeight,
                    faceWidth / frameWidth,
                    faceHeight / frameHeight,
                )
            }
        } finally {
            bitmap.recycle()
        }
    }

    /** The picture upright, at most [MAX_SIDE] on a side, as [FaceDetector] needs it (565, even width). */
    private fun decode(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_SIDE) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        val decoded = BitmapFactory.decodeFile(path, options) ?: return null

        val rotation = when (
            ExifInterface(path).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        ) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        val evenWidth = decoded.width - decoded.width % 2
        val matrix = Matrix().apply { if (rotation != 0f) postRotate(rotation) }
        val upright = Bitmap.createBitmap(decoded, 0, 0, evenWidth, decoded.height, matrix, true)
        if (upright !== decoded) decoded.recycle()

        // A quarter turn can leave an odd width; FaceDetector needs an even one.
        if (upright.width % 2 == 0 && upright.config == Bitmap.Config.RGB_565) return upright
        val fixed = Bitmap.createBitmap(
            upright, 0, 0, upright.width - upright.width % 2, upright.height,
        ).copy(Bitmap.Config.RGB_565, false)
        upright.recycle()
        return fixed
    }
}
