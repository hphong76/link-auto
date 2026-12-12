package com.thp.linkauto

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import kotlin.math.abs
import kotlin.math.sqrt

object DigitOcr {

    private const val TW = 12
    private const val TH = 16
    private const val VEC_LEN = TW * TH

    private data class GlyphTemplate(
        val ch: Char,
        val vec: FloatArray,
        val aspect: Float
    )

    private val templates: List<GlyphTemplate> by lazy { buildTemplates() }

    private fun buildTemplates(): List<GlyphTemplate> {
        val chars = charArrayOf('0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'K', 'M', 'B', 'T')
        val fonts = arrayOf(
            Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD),
            Typeface.DEFAULT_BOLD
        )
        val out = ArrayList<GlyphTemplate>(chars.size * fonts.size)
        val bmp = Bitmap.createBitmap(56, 68, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = 46f
            textAlign = Paint.Align.CENTER
        }
        val pixels = IntArray(56 * 68)

        for (tf in fonts) {
            paint.typeface = tf
            for (ch in chars) {
                bmp.eraseColor(Color.BLACK)
                canvas.drawText(ch.toString(), 28f, 50f, paint)
                bmp.getPixels(pixels, 0, 56, 0, 0, 56, 68)

                var minX = 56; var maxX = -1
                var minY = 68; var maxY = -1
                for (y in 0 until 68) {
                    val row = y * 56
                    for (x in 0 until 56) {
                        if (Color.red(pixels[row + x]) > 90) {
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
                    val sy = (minY + ((ty + 0.5f) / TH) * bh).toInt().coerceIn(minY, maxY)
                    val row = sy * 56
                    for (tx in 0 until TW) {
                        val sx = (minX + ((tx + 0.5f) / TW) * bw).toInt().coerceIn(minX, maxX)
                        raw[ty * TW + tx] = Color.red(pixels[row + sx]) / 255f
                    }
                }
                val norm = normalize(raw) ?: continue
                out.add(GlyphTemplate(ch, norm, bw / bh))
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

    fun classifyGlyph(
        mask: BooleanArray,
        mw: Int,
        minX: Int,
        maxX: Int,
        minY: Int,
        maxY: Int
    ): Pair<Char, Float> {
        val bw = (maxX - minX + 1).toFloat()
        val bh = (maxY - minY + 1).toFloat()
        if (bw < 1f || bh < 3f) return Pair('?', -1f)

        val aspect = bw / bh
        val raw = FloatArray(VEC_LEN)
        for (ty in 0 until TH) {
            val y0 = (minY + (ty * bh) / TH).toInt().coerceIn(minY, maxY)
            val y1 = (minY + ((ty + 1) * bh) / TH).toInt().coerceIn(y0, maxY)
            for (tx in 0 until TW) {
                val x0 = (minX + (tx * bw) / TW).toInt().coerceIn(minX, maxX)
                val x1 = (minX + ((tx + 1) * bw) / TW).toInt().coerceIn(x0, maxX)
                var hit = 0; var tot = 0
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

        val vec = normalize(raw) ?: return Pair('?', -1f)
        var bestCh = '?'
        var bestScore = -99f

        for (t in templates) {
            var dot = 0f
            for (i in 0 until VEC_LEN) dot += vec[i] * t.vec[i]
            val aspectPen = abs(aspect - t.aspect) * 0.32f
            val sc = dot - aspectPen
            if (sc > bestScore) {
                bestScore = sc
                bestCh = t.ch
            }
        }
        return Pair(bestCh, bestScore)
    }

    fun parsePowerOf2(rawText: String): Pair<Long, Float> {
        val s = rawText.trim().uppercase()
        if (s.isEmpty() || s.contains('?')) return Pair(0L, 0f)

        val last = s.last()
        val multExp = when (last) {
            'K' -> 10
            'M' -> 20
            'B' -> 30
            'T' -> 40
            else -> 0
        }

        val numPart = if (multExp > 0) s.dropLast(1) else s
        val num = numPart.toLongOrNull() ?: return Pair(0L, 0f)
        if (num <= 0L) return Pair(0L, 0f)

        if (multExp == 0) {
            // Chính xác lũy thừa của 2 (2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048...)
            if (num >= 2L && (num and (num - 1L)) == 0L) {
                return Pair(num, 1.0f)
            }
            // Nếu OCR lệch nhẹ 1 chữ số (ví dụ 68 -> 64, 126 -> 128), khớp về lũy thừa 2 gần nhất cùng độ dài
            var bestP2 = 0L
            var bestRel = 1.0
            for (e in 1..20) {
                val p = 1L shl e
                if (p.toString().length != numPart.length) continue
                val rel = abs(num - p).toDouble() / p.toDouble()
                if (rel < bestRel) {
                    bestRel = rel
                    bestP2 = p
                }
            }
            return if (bestP2 > 0L && bestRel <= 0.16) Pair(bestP2, 0.55f) else Pair(0L, 0f)
        } else {
            // Dạng rút gọn 1K, 2K, 4K, 8K, 16K, 32K, 64K/65K, 128K/131K...
            var bestP2 = 0L
            var bestRel = 1.0
            val approx = num.toDouble() * (1L shl multExp).toDouble()
            for (e in multExp..(multExp + 10).coerceAtMost(50)) {
                val p = 1L shl e
                val rel = abs(approx - p.toDouble()) / p.toDouble()
                if (rel < bestRel) {
                    bestRel = rel
                    bestP2 = p
                }
            }
            return if (bestP2 > 0L && bestRel <= 0.18) Pair(bestP2, 0.92f) else Pair(0L, 0f)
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
