package com.thp.linkauto

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import kotlin.math.abs
import kotlin.math.sqrt

object DigitOcr {

    private const val TW = 28
    private const val TH = 16
    private const val VEC_LEN = TW * TH

    private data class NumberTemplate(
        val value: Long,
        val label: String,
        val vec: FloatArray,
        val aspect: Float
    )

    private val TARGET_ENTRIES: Array<Pair<Long, String>> = arrayOf(
        2L to "2",
        4L to "4",
        8L to "8",
        16L to "16",
        32L to "32",
        64L to "64",
        128L to "128",
        256L to "256",
        512L to "512",
        1024L to "1024",
        2048L to "2048",
        4096L to "4096",
        8192L to "8192",
        1024L to "1K",
        2048L to "2K",
        4096L to "4K",
        8192L to "8K",
        16384L to "16K",
        32768L to "32K",
        65536L to "64K",
        65536L to "65K",
        131072L to "128K",
        131072L to "131K",
        262144L to "256K",
        262144L to "262K",
        524288L to "512K",
        524288L to "524K",
        1048576L to "1M",
        2097152L to "2M",
        4194304L to "4M",
        8388608L to "8M",
        16777216L to "16M",
        33554432L to "32M",
        67108864L to "64M"
    )

    private val templates: List<NumberTemplate> by lazy { buildTemplates() }

    private fun buildTemplates(): List<NumberTemplate> {
        val bwCanvas = 220
        val bhCanvas = 76
        val bmp = Bitmap.createBitmap(bwCanvas, bhCanvas, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pixels = IntArray(bwCanvas * bhCanvas)

        val fonts = arrayOf(
            Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD),
            Typeface.DEFAULT_BOLD
        )
        val spacings = floatArrayOf(0.0f, -0.045f)

        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 46f
            textAlign = Paint.Align.CENTER
        }

        val out = ArrayList<NumberTemplate>(TARGET_ENTRIES.size * 4)

        for (tf in fonts) {
            paint.typeface = tf
            for (ls in spacings) {
                paint.letterSpacing = ls
                for ((value, label) in TARGET_ENTRIES) {
                    bmp.eraseColor(Color.BLACK)
                    canvas.drawText(label, bwCanvas / 2f, 54f, paint)
                    bmp.getPixels(pixels, 0, bwCanvas, 0, 0, bwCanvas, bhCanvas)

                    var minX = bwCanvas; var maxX = -1
                    var minY = bhCanvas; var maxY = -1
                    for (y in 0 until bhCanvas) {
                        val row = y * bwCanvas
                        for (x in 0 until bwCanvas) {
                            if (Color.red(pixels[row + x]) > 95) {
                                if (x < minX) minX = x
                                if (x > maxX) maxX = x
                                if (y < minY) minY = y
                                if (y > maxY) maxY = y
                            }
                        }
                    }
                    if (maxX <= minX || maxY <= minY) continue

                    val bw = (maxX - minX + 1).toFloat()
                    val bh = (maxY - minY + 1).toFloat()
                    val raw = FloatArray(VEC_LEN)

                    for (ty in 0 until TH) {
                        val y0 = (minY + (ty * bh) / TH).toInt().coerceIn(minY, maxY)
                        val y1 = (minY + ((ty + 1) * bh) / TH).toInt().coerceIn(y0, maxY)
                        for (tx in 0 until TW) {
                            val x0 = (minX + (tx * bw) / TW).toInt().coerceIn(minX, maxX)
                            val x1 = (minX + ((tx + 1) * bw) / TW).toInt().coerceIn(x0, maxX)
                            var sum = 0f
                            var tot = 0
                            for (yy in y0..y1) {
                                val row = yy * bwCanvas
                                for (xx in x0..x1) {
                                    sum += if (Color.red(pixels[row + xx]) > 95) 1f else 0f
                                    tot++
                                }
                            }
                            raw[ty * TW + tx] = if (tot > 0) sum / tot else 0f
                        }
                    }

                    val norm = normalize(raw) ?: continue
                    out.add(NumberTemplate(value, label, norm, bw / bh))
                }
            }
        }

        bmp.recycle()
        return out
    }

    private fun normalize(v: FloatArray): FloatArray? {
        var mean = 0f
        for (x in v) mean += x
        mean /= v.size
        var sq = 0f
        val res = FloatArray(v.size)
        for (i in v.indices) {
            val d = v[i] - mean
            res[i] = d
            sq += d * d
        }
        val mag = sqrt(sq)
        if (mag < 1e-4f) return null
        for (i in res.indices) res[i] /= mag
        return res
    }

    fun classifyWholeMask(
        mask: BooleanArray,
        mw: Int,
        minX: Int,
        maxX: Int,
        minY: Int,
        maxY: Int
    ): Pair<Long, Float> {
        val bw = (maxX - minX + 1).toFloat()
        val bh = (maxY - minY + 1).toFloat()
        if (bw < 4f || bh < 8f) return Pair(0L, 0f)

        val aspect = bw / bh
        val raw = FloatArray(VEC_LEN)

        for (ty in 0 until TH) {
            val y0 = (minY + (ty * bh) / TH).toInt().coerceIn(minY, maxY)
            val y1 = (minY + ((ty + 1) * bh) / TH).toInt().coerceIn(y0, maxY)
            for (tx in 0 until TW) {
                val x0 = (minX + (tx * bw) / TW).toInt().coerceIn(minX, maxX)
                val x1 = (minX + ((tx + 1) * bw) / TW).toInt().coerceIn(x0, maxX)
                var hit = 0
                var tot = 0
                for (yy in y0..y1) {
                    val row = yy * mw
                    for (xx in x0..x1) {
                        if (mask[row + xx]) hit++
                        tot++
                    }
                }
                raw[ty * TW + tx] = if (tot > 0) hit.toFloat() / tot else 0f
            }
        }

        val vec = normalize(raw) ?: return Pair(0L, 0f)
        var bestVal = 0L
        var bestScore = -99f

        for (t in templates) {
            val aspectDiff = abs(aspect - t.aspect)
            if (aspectDiff > 0.55f) continue
            var dot = 0f
            for (i in 0 until VEC_LEN) dot += vec[i] * t.vec[i]
            val score = dot - aspectDiff * 0.42f
            if (score > bestScore) {
                bestScore = score
                bestVal = t.value
            }
        }

        return if (bestVal > 0L && bestScore >= 0.36f) {
            Pair(bestVal, bestScore)
        } else {
            Pair(0L, 0f)
        }
    }

    fun formatValue(v: Long): String {
        if (v <= 0L) return "?"
        return when {
            v < 10_000L -> v.toString()
            v < 1_000_000L -> "${v / 1_000L}K"
            v < 1_000_000_000L -> "${v / 1_000_000L}M"
            else -> "${v / 1_000_000_000L}B"
        }
    }
}
