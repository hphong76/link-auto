#!/data/data/com.termux/files/usr/bin/bash
set -e
cd ~/linkauto

# 1. Nâng phiên bản lên LinkAuto v1.1 trên workflow, Gradle, strings và giao diện
sed -i 's/v1\.0/v1.1/g' .github/workflows/build.yml
sed -i 's/versionCode = [0-9]*/versionCode = 2/; s/versionName = "[^"]*"/versionName = "1.1"/' app/build.gradle.kts
sed -i 's/v1\.0/v1.1/g' app/src/main/res/values/strings.xml
sed -i 's/v1\.0/v1.1/g; s/y = 75/y = 28/' app/src/main/java/com/thp/linkauto/OverlayService.kt
sed -i 's/v1\.0/v1.1/g' app/src/main/java/com/thp/linkauto/MainActivity.kt

# 2. DigitOcr.kt — So khớp nguyên cụm số 28x16 (miễn nhiễm lỗi dính số 64, 16, 128)
cat << 'EOF' > app/src/main/java/com/thp/linkauto/DigitOcr.kt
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
EOF

# 3. LinkSolver.kt — Trích xuất chữ không màu ở độ phân giải gốc step=1 + bỏ qua vương miện/sao/kim cương + đồng thuận an toàn
cat << 'EOF' > app/src/main/java/com/thp/linkauto/LinkSolver.kt
package com.thp.linkauto

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.RectF
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.sqrt

data class BoardScan(
    val grid: Array<LongArray>,
    val diamonds: Array<BooleanArray>,
    val validCells: Int
)

data class ChainMove(
    val cells: List<Pair<Int, Int>>,
    val points: List<Pair<Float, Float>>,
    val startVal: Long,
    val sumVal: Long,
    val resultVal: Long,
    val diamondHits: Int,
    val score: Double
)

object LinkSolver {

    const val COLS = 5
    const val ROWS = 8

    private data class CompBox(
        val nodes: IntArray,
        val minX: Int,
        val maxX: Int,
        val minY: Int,
        val maxY: Int
    ) {
        val gw: Int get() = maxX - minX + 1
        val gh: Int get() = maxY - minY + 1
        val cy: Float get() = (minY + maxY) / 2f
    }

    private data class RawCell(
        val r: Int,
        val c: Int,
        val bgR: Int,
        val bgG: Int,
        val bgB: Int,
        val textIsDark: Boolean,
        val aspect: Float,
        val ocrVal: Long,
        val ocrConf: Float,
        val hasDiamond: Boolean
    )

    private data class KnownColor(
        val value: Long,
        val isDark: Boolean,
        val minAspect: Float,
        val maxAspect: Float,
        val r: Int,
        val g: Int,
        val b: Int
    )

    private val KNOWN_COLORS = arrayOf(
        KnownColor(2L, false, 0.35f, 0.90f, 155, 114, 207),
        KnownColor(4L, false, 0.35f, 0.92f, 132, 182, 232),
        KnownColor(8L, false, 0.35f, 0.90f, 98, 168, 142),
        KnownColor(16L, false, 0.85f, 1.45f, 212, 125, 68),
        KnownColor(32L, false, 0.95f, 1.55f, 206, 106, 133),
        KnownColor(64L, true, 0.95f, 1.60f, 232, 190, 74)
    )

    private fun rgbDist(r1: Int, g1: Int, b1: Int, r2: Int, g2: Int, b2: Int): Double {
        val dr = (r1 - r2).toDouble()
        val dg = (g1 - g2).toDouble()
        val db = (b1 - b2).toDouble()
        return sqrt(dr * dr + dg * dg + db * db)
    }

    private fun colorDiff(r1: Int, g1: Int, b1: Int, r2: Int, g2: Int, b2: Int): Double {
        val rgbD = rgbDist(r1, g1, b1, r2, g2, b2)
        val l1 = 0.299 * r1 + 0.587 * g1 + 0.114 * b1
        val l2 = 0.299 * r2 + 0.587 * g2 + 0.114 * b2
        return maxOf(rgbD, abs(l1 - l2) * 1.45)
    }

    private fun pixelLum(p: Int): Double =
        0.299 * Color.red(p) + 0.587 * Color.green(p) + 0.114 * Color.blue(p)

    private fun pixelChroma(p: Int): Int {
        val r = Color.red(p); val g = Color.green(p); val b = Color.blue(p)
        return maxOf(r, maxOf(g, b)) - minOf(r, minOf(g, b))
    }

    private fun isTilePixel(p: Int): Boolean = pixelLum(p) > 48.0 && pixelChroma(p) > 22

    fun autoDetectGrid(bmp: Bitmap): RectF? {
        val w = bmp.width
        val h = bmp.height
        if (w < 300 || h < 500) return null

        val yStart = (h * 0.09f).toInt()
        val yEnd = (h * 0.85f).toInt().coerceAtMost(h - 2)
        val scanH = yEnd - yStart
        if (scanH < 200) return null

        val buf = IntArray(w * scanH)
        bmp.getPixels(buf, 0, w, 0, yStart, w, scanH)

        val xMin = (w * 0.04f).toInt()
        val xMax = (w * 0.96f).toInt()
        val xSamples = (xMax - xMin) / 4 + 1

        val rowHasTiles = BooleanArray(scanH)
        for (ry in 0 until scanH) {
            val rowOff = ry * w
            var hits = 0
            var x = xMin
            while (x <= xMax) {
                if (isTilePixel(buf[rowOff + x])) hits++
                x += 4
            }
            rowHasTiles[ry] = hits.toFloat() / xSamples >= 0.45f
        }

        val bands = ArrayList<Pair<Int, Int>>(12)
        var curStart = -1
        for (ry in 0 until scanH) {
            if (rowHasTiles[ry]) {
                if (curStart == -1) curStart = ry
            } else if (curStart != -1) {
                if (ry - curStart >= 30) bands.add(Pair(curStart, ry - 1))
                curStart = -1
            }
        }
        if (curStart != -1 && scanH - curStart >= 30) bands.add(Pair(curStart, scanH - 1))
        if (bands.size < 6) return null

        val pickedBands = if (bands.size == 8) {
            bands
        } else if (bands.size > 8) {
            var bestIdx = 0
            var bestVar = Double.MAX_VALUE
            for (i in 0..(bands.size - 8)) {
                var meanH = 0.0
                for (k in 0 until 8) meanH += (bands[i + k].second - bands[i + k].first)
                meanH /= 8.0
                var v = 0.0
                for (k in 0 until 8) {
                    val d = (bands[i + k].second - bands[i + k].first) - meanH
                    v += d * d
                }
                if (v < bestVar) {
                    bestVar = v
                    bestIdx = i
                }
            }
            bands.subList(bestIdx, bestIdx + 8)
        } else {
            bands
        }

        val topY = yStart + pickedBands.first().first
        val botY = yStart + pickedBands.last().second

        val colHits = IntArray(w)
        var totalBandRows = 0
        for ((bTop, bBot) in pickedBands) {
            val mid1 = bTop + (bBot - bTop) / 3
            val mid2 = bTop + (bBot - bTop) * 2 / 3
            for (ry in intArrayOf(mid1, mid2)) {
                totalBandRows++
                val rowOff = ry * w
                for (x in 0 until w) {
                    if (isTilePixel(buf[rowOff + x])) colHits[x]++
                }
            }
        }
        if (totalBandRows == 0) return null

        val colThresh = (totalBandRows * 0.55f).toInt().coerceAtLeast(3)
        var leftX = -1; var rightX = -1
        for (x in (w * 0.01f).toInt()..(w * 0.99f).toInt()) {
            if (colHits[x] >= colThresh) {
                if (leftX == -1) leftX = x
                rightX = x
            }
        }
        if (leftX < 0 || rightX - leftX < w * 0.55f) return null

        val detW = (rightX - leftX + 1).toFloat()
        val detH = (botY - topY + 1).toFloat()
        val ratio = detH / detW
        if (ratio < 1.25f || ratio > 2.10f) return null

        val halfGapX = (detW / COLS) * 0.065f
        val halfGapY = (detH / ROWS) * 0.065f
        return RectF(
            (leftX - halfGapX).coerceAtLeast(0f),
            (topY - halfGapY).coerceAtLeast(0f),
            (rightX + halfGapX).coerceAtMost(w - 1f),
            (botY + halfGapY).coerceAtMost(h - 1f)
        )
    }

    fun isLikely2248Board(bmp: Bitmap, gridRect: RectF): Boolean {
        if (gridRect.width() < bmp.width * 0.50f || gridRect.height() < bmp.width * 0.80f) return false
        val cw = gridRect.width() / COLS
        val ch = gridRect.height() / ROWS
        var colorfulTiles = 0
        for (r in 0 until ROWS) {
            val py = (gridRect.top + (r + 0.22f) * ch).toInt().coerceIn(0, bmp.height - 1)
            for (c in 0 until COLS) {
                val px = (gridRect.left + (c + 0.22f) * cw).toInt().coerceIn(0, bmp.width - 1)
                if (isTilePixel(bmp.getPixel(px, py))) colorfulTiles++
            }
        }
        return colorfulTiles >= 30
    }

    fun countChangedSamples(bmp1: Bitmap, bmp2: Bitmap, gridRect: RectF): Int {
        if (bmp1.width != bmp2.width || bmp1.height != bmp2.height) return 999
        val cw = gridRect.width() / COLS
        val ch = gridRect.height() / ROWS
        var changed = 0
        for (r in 0 until ROWS) {
            val py = (gridRect.top + (r + 0.24f) * ch).toInt().coerceIn(0, bmp1.height - 1)
            val py2 = (gridRect.top + (r + 0.50f) * ch).toInt().coerceIn(0, bmp1.height - 1)
            for (c in 0 until COLS) {
                val px = (gridRect.left + (c + 0.24f) * cw).toInt().coerceIn(0, bmp1.width - 1)
                val px2 = (gridRect.left + (c + 0.50f) * cw).toInt().coerceIn(0, bmp1.width - 1)
                val p1 = bmp1.getPixel(px, py)
                val p2 = bmp2.getPixel(px, py)
                val q1 = bmp1.getPixel(px2, py2)
                val q2 = bmp2.getPixel(px2, py2)
                val d1 = rgbDist(Color.red(p1), Color.green(p1), Color.blue(p1), Color.red(p2), Color.green(p2), Color.blue(p2))
                val d2 = rgbDist(Color.red(q1), Color.green(q1), Color.blue(q1), Color.red(q2), Color.green(q2), Color.blue(q2))
                if (d1 > 24.0 || d2 > 28.0) changed++
            }
        }
        return changed
    }

    fun isFrameStable(bmp1: Bitmap, bmp2: Bitmap, gridRect: RectF): Boolean {
        return countChangedSamples(bmp1, bmp2, gridRect) <= 1
    }

    private fun readSingleCell(
        bBuf: IntArray,
        bw: Int,
        bh: Int,
        bLeft: Int,
        bTop: Int,
        cLeft: Float,
        cTop: Float,
        cw: Float,
        ch: Float,
        r: Int,
        c: Int
    ): RawCell {
        fun pxAt(absX: Int, absY: Int): Int {
            val lx = (absX - bLeft).coerceIn(0, bw - 1)
            val ly = (absY - bTop).coerceIn(0, bh - 1)
            return bBuf[ly * bw + lx]
        }

        // Lấy trung vị màu nền từ 16 điểm tránh vùng góc kim cương & vương miện phía trên
        val ringPts = arrayOf(
            Pair(0.16f, 0.28f), Pair(0.16f, 0.44f), Pair(0.16f, 0.60f), Pair(0.16f, 0.76f),
            Pair(0.84f, 0.42f), Pair(0.84f, 0.58f), Pair(0.84f, 0.74f), Pair(0.24f, 0.84f),
            Pair(0.38f, 0.84f), Pair(0.50f, 0.84f), Pair(0.62f, 0.84f), Pair(0.76f, 0.84f),
            Pair(0.24f, 0.22f), Pair(0.24f, 0.76f), Pair(0.76f, 0.76f), Pair(0.50f, 0.78f)
        )
        val rA = IntArray(ringPts.size)
        val gA = IntArray(ringPts.size)
        val bA = IntArray(ringPts.size)
        for (i in ringPts.indices) {
            val p = pxAt((cLeft + cw * ringPts[i].first).toInt(), (cTop + ch * ringPts[i].second).toInt())
            rA[i] = Color.red(p); gA[i] = Color.green(p); bA[i] = Color.blue(p)
        }
        rA.sort(); gA.sort(); bA.sort()
        val m = ringPts.size / 2
        val bgR = rA[m]; val bgG = gA[m]; val bgB = bA[m]
        val bgLum = 0.299 * bgR + 0.587 * bgG + 0.114 * bgB

        // Kiểm tra icon kim cương xanh ở góc trên-phải
        var cyanHits = 0
        for (iy in 0..3) {
            val py = (cTop + ch * (0.11f + iy * 0.055f)).toInt()
            for (ix in 0..3) {
                val px = (cLeft + cw * (0.68f + ix * 0.06f)).toInt()
                val p = pxAt(px, py)
                val pr = Color.red(p); val pg = Color.green(p); val pb = Color.blue(p)
                if (pb > 175 && pg > 155 && pb - pr > 55 && colorDiff(pr, pg, pb, bgR, bgG, bgB) > 52.0) {
                    cyanHits++
                }
            }
        }
        val hasDiamond = cyanHits >= 4

        // Quét full độ phân giải (step = 1) vùng lõi chứa chữ số ở giữa ô
        val x0 = (cLeft + cw * 0.09f).toInt()
        val x1 = (cLeft + cw * 0.91f).toInt()
        val y0 = (cTop + ch * 0.26f).toInt()
        val y1 = (cTop + ch * 0.77f).toInt()
        val mw = (x1 - x0 + 1).coerceAtLeast(1)
        val mh = (y1 - y0 + 1).coerceAtLeast(1)
        if (mw < 16 || mh < 14) {
            return RawCell(r, c, bgR, bgG, bgB, false, 0f, 0L, 0f, hasDiamond)
        }

        // Xác định chữ TRẮNG hay chữ ĐEN dựa trên pixel không màu (bỏ qua vương miện/sao/kim cương có màu rực)
        var whiteCnt = 0
        var darkCnt = 0
        val cy0 = (mh * 0.20f).toInt()
        val cy1 = (mh * 0.80f).toInt()
        val cx0 = (mw * 0.18f).toInt()
        val cx1 = (mw * 0.82f).toInt()
        for (gy in cy0..cy1 step 2) {
            val py = y0 + gy
            for (gx in cx0..cx1 step 2) {
                val p = pxAt(x0 + gx, py)
                val lum = pixelLum(p)
                val chm = pixelChroma(p)
                if (lum > 192.0 && chm < 50 && lum - bgLum > 22.0) {
                    whiteCnt++
                } else if (lum < 92.0 && chm < 52 && bgLum - lum > 52.0) {
                    darkCnt++
                }
            }
        }
        val textIsDark = darkCnt > whiteCnt && darkCnt >= 10

        val rawMask = BooleanArray(mw * mh)
        for (gy in 0 until mh) {
            val py = y0 + gy
            val rowOff = gy * mw
            for (gx in 0 until mw) {
                if (hasDiamond && gx > mw * 0.76f && gy < mh * 0.24f) continue
                val p = pxAt(x0 + gx, py)
                val lum = pixelLum(p)
                val chm = pixelChroma(p)
                val isInk = if (textIsDark) {
                    lum < 104.0 && chm < 58 && (bgLum - lum) > 45.0
                } else {
                    lum > 186.0 && chm < 56 && (lum - bgLum) > 20.0
                }
                if (isInk) rawMask[rowOff + gx] = true
            }
        }

        // Lọc cụm liên thông 4-hướng ở độ phân giải gốc để bỏ hoàn toàn viền, sao góc, chấm sáng kim cương
        val visited = BooleanArray(mw * mh)
        val queue = IntArray(mw * mh)
        val comps = ArrayList<CompBox>(8)
        val minArea = (mh * 0.45f).toInt().coerceAtLeast(18)

        for (i in rawMask.indices) {
            if (!rawMask[i] || visited[i]) continue
            var qh = 0; var qt = 0
            var gMinX = Int.MAX_VALUE; var gMaxX = -1
            var gMinY = Int.MAX_VALUE; var gMaxY = -1
            visited[i] = true
            queue[qt++] = i

            while (qh < qt) {
                val cur = queue[qh++]
                val gx = cur % mw
                val gy = cur / mw
                if (gx < gMinX) gMinX = gx
                if (gx > gMaxX) gMaxX = gx
                if (gy < gMinY) gMinY = gy
                if (gy > gMaxY) gMaxY = gy

                if (gx > 0 && rawMask[cur - 1] && !visited[cur - 1]) { visited[cur - 1] = true; queue[qt++] = cur - 1 }
                if (gx + 1 < mw && rawMask[cur + 1] && !visited[cur + 1]) { visited[cur + 1] = true; queue[qt++] = cur + 1 }
                if (gy > 0 && rawMask[cur - mw] && !visited[cur - mw]) { visited[cur - mw] = true; queue[qt++] = cur - mw }
                if (gy + 1 < mh && rawMask[cur + mw] && !visited[cur + mw]) { visited[cur + mw] = true; queue[qt++] = cur + mw }
            }

            val gh = gMaxY - gMinY + 1
            val gw = gMaxX - gMinX + 1
            val cy = (gMinY + gMaxY) / 2f
            if (qt >= minArea && gh >= (mh * 0.22f).toInt() && gh <= (mh * 0.92f).toInt() && gw >= 3) {
                // Bỏ qua vật thể lạ nằm sát mép trên/dưới (vương miện, chấm trang trí)
                if (cy in (mh * 0.22f)..(mh * 0.80f)) {
                    comps.add(CompBox(queue.copyOf(qt), gMinX, gMaxX, gMinY, gMaxY))
                }
            }
        }

        if (comps.isEmpty()) {
            return RawCell(r, c, bgR, bgG, bgB, textIsDark, 0f, 0L, 0f, hasDiamond)
        }

        val maxH = comps.maxOf { it.gh }
        val tallComps = comps.filter { it.gh >= maxH * 0.72f }
        val refCy = if (tallComps.isNotEmpty()) tallComps.map { it.cy }.average().toFloat() else mh / 2f

        val kept = comps.filter {
            it.gh >= maxH * 0.62f && abs(it.cy - refCy) <= maxH * 0.36f
        }
        if (kept.isEmpty()) {
            return RawCell(r, c, bgR, bgG, bgB, textIsDark, 0f, 0L, 0f, hasDiamond)
        }

        val cleanMask = BooleanArray(mw * mh)
        var minX = Int.MAX_VALUE; var maxX = -1
        var minY = Int.MAX_VALUE; var maxY = -1
        for (cp in kept) {
            if (cp.minX < minX) minX = cp.minX
            if (cp.maxX > maxX) maxX = cp.maxX
            if (cp.minY < minY) minY = cp.minY
            if (cp.maxY > maxY) maxY = cp.maxY
            for (node in cp.nodes) cleanMask[node] = true
        }

        val aspect = (maxX - minX + 1).toFloat() / (maxY - minY + 1).toFloat()
        val (ocrVal, ocrConf) = DigitOcr.classifyWholeMask(cleanMask, mw, minX, maxX, minY, maxY)
        return RawCell(r, c, bgR, bgG, bgB, textIsDark, aspect, ocrVal, ocrConf, hasDiamond)
    }

    fun scanBoard(bmp: Bitmap, cfg: ConfigStore): BoardScan {
        val gridRect = cfg.gridRect
        val bL = gridRect.left.toInt().coerceIn(0, bmp.width - 2)
        val bT = gridRect.top.toInt().coerceIn(0, bmp.height - 2)
        val bR = gridRect.right.toInt().coerceIn(bL + 1, bmp.width - 1)
        val bB = gridRect.bottom.toInt().coerceIn(bT + 1, bmp.height - 1)
        val bw = bR - bL + 1
        val bh = bB - bT + 1
        val bBuf = IntArray(bw * bh)
        bmp.getPixels(bBuf, 0, bw, bL, bT, bw, bh)

        val cw = gridRect.width() / COLS
        val ch = gridRect.height() / ROWS

        val rawList = ArrayList<RawCell>(ROWS * COLS)
        val diamonds = Array(ROWS) { BooleanArray(COLS) }

        for (r in 0 until ROWS) {
            for (c in 0 until COLS) {
                val cell = readSingleCell(
                    bBuf, bw, bh, bL, bT,
                    gridRect.left + c * cw,
                    gridRect.top + r * ch,
                    cw, ch, r, c
                )
                rawList.add(cell)
                diamonds[r][c] = cell.hasDiamond
            }
        }

        // Chỉ gom cụm các ô cùng MÀU NỀN + cùng CHỮ SÁNG/TỐI + cùng TỈ LỆ KHUNG CHỮ (không bao giờ trộn 16 với 128 hay 64 với 8!)
        val clusters = ArrayList<MutableList<RawCell>>()
        for (cell in rawList) {
            var matched: MutableList<RawCell>? = null
            for (cl in clusters) {
                val rep = cl[0]
                if (rep.textIsDark == cell.textIsDark &&
                    abs(rep.aspect - cell.aspect) < 0.16f &&
                    rgbDist(rep.bgR, rep.bgG, rep.bgB, cell.bgR, cell.bgG, cell.bgB) < 18.0
                ) {
                    matched = cl
                    break
                }
            }
            if (matched != null) matched.add(cell)
            else clusters.add(mutableListOf(cell))
        }

        val grid = Array(ROWS) { LongArray(COLS) }
        var validCells = 0

        for (cl in clusters) {
            val votes = HashMap<Long, Float>()
            var sr = 0L; var sg = 0L; var sb = 0L
            var aspSum = 0f
            for (cell in cl) {
                sr += cell.bgR; sg += cell.bgG; sb += cell.bgB
                aspSum += cell.aspect
                if (cell.ocrVal > 0L) {
                    votes[cell.ocrVal] = (votes[cell.ocrVal] ?: 0f) + cell.ocrConf
                }
            }
            val avgR = (sr / cl.size).toInt()
            val avgG = (sg / cl.size).toInt()
            val avgB = (sb / cl.size).toInt()
            val avgAsp = aspSum / cl.size
            val isDark = cl[0].textIsDark

            for (kc in KNOWN_COLORS) {
                if (kc.isDark == isDark &&
                    avgAsp in kc.minAspect..kc.maxAspect &&
                    rgbDist(avgR, avgG, avgB, kc.r, kc.g, kc.b) < 32.0
                ) {
                    votes[kc.value] = (votes[kc.value] ?: 0f) + 0.35f
                }
            }

            val topVote = votes.maxByOrNull { it.value }
            val clusterVal = if (topVote != null && topVote.value >= 0.45f) topVote.key else 0L

            for (cell in cl) {
                val v = when {
                    cell.ocrConf >= 0.72f -> cell.ocrVal
                    clusterVal > 0L -> clusterVal
                    else -> cell.ocrVal
                }
                grid[cell.r][cell.c] = v
                if (v > 0L) validCells++
            }
        }

        return BoardScan(grid, diamonds, validCells)
    }

    private fun nextPowerOf2(sum: Long): Long {
        if (sum <= 2L) return 2L
        var p = 2L
        while (p < sum && p < (1L shl 55)) p = p shl 1
        return p
    }

    private fun log2Val(v: Long): Double = if (v <= 1L) 0.0 else ln(v.toDouble()) / ln(2.0)

    fun findBestChain(
        scan: BoardScan,
        gridRect: RectF,
        preferLongChain: Boolean = false,
        forbidden: Set<Triple<Int, Int, Int>> = emptySet()
    ): ChainMove? {
        val grid = scan.grid
        val diamonds = scan.diamonds
        val cw = gridRect.width() / COLS
        val ch = gridRect.height() / ROWS

        var bestCells: List<Pair<Int, Int>>? = null
        var bestScore = Double.NEGATIVE_INFINITY
        var bestStartVal = 0L
        var bestSum = 0L
        var bestResVal = 0L
        var bestDiamonds = 0

        val pathR = IntArray(20)
        val pathC = IntArray(20)
        val maxDepth = 16

        for (sr in 0 until ROWS) {
            for (sc in 0 until COLS) {
                val startVal = grid[sr][sc]
                if (startVal <= 0L) continue

                var hasPair = false
                for (dr in -1..1) {
                    for (dc in -1..1) {
                        if (dr == 0 && dc == 0) continue
                        val nr = sr + dr; val nc = sc + dc
                        if (nr in 0 until ROWS && nc in 0 until COLS && grid[nr][nc] == startVal) {
                            hasPair = true; break
                        }
                    }
                    if (hasPair) break
                }
                if (!hasPair) continue

                var nodeBudget = 1600

                fun evalChain(len: Int, visitedMask: Long, sum: Long, diaHits: Int, maxTile: Long) {
                    val endR = pathR[len - 1]
                    val endC = pathC[len - 1]
                    val startId = sr * COLS + sc
                    val endId = endR * COLS + endC
                    if (forbidden.contains(Triple(startId, endId, len))) return

                    val resVal = nextPowerOf2(sum)
                    val resExp = log2Val(resVal)

                    var nextMatchBonus = 0.0
                    for (dr in -1..1) {
                        for (dc in -1..1) {
                            if (dr == 0 && dc == 0) continue
                            val nr = endR + dr; val nc = endC + dc
                            if (nr !in 0 until ROWS || nc !in 0 until COLS) continue
                            val nid = nr * COLS + nc
                            if (((visitedMask ushr nid) and 1L) != 0L) continue
                            val nv = grid[nr][nc]
                            if (nv == resVal) nextMatchBonus += 24.0
                            else if (nv == resVal * 2L) nextMatchBonus += 10.0
                            else if (nv == resVal / 2L) nextMatchBonus += 6.0
                        }
                    }

                    val fillRatio = sum.toDouble() / resVal.toDouble()
                    val exactBonus = if (sum == resVal) 10.0 else if (fillRatio >= 0.75) 4.0 else -5.0
                    val tierUpBonus = if (resVal > maxTile) 22.0 else 0.0

                    val scVal = if (preferLongChain) {
                        len * 26.0 + resExp * 18.0 + diaHits * 42.0 + nextMatchBonus * 0.7 + endR * 2.5 + exactBonus
                    } else {
                        resExp * 29.0 + len * 13.5 + tierUpBonus + diaHits * 45.0 + nextMatchBonus + endR * 3.5 + exactBonus
                    }

                    if (scVal > bestScore) {
                        bestScore = scVal
                        val list = ArrayList<Pair<Int, Int>>(len)
                        for (i in 0 until len) list.add(Pair(pathR[i], pathC[i]))
                        bestCells = list
                        bestStartVal = startVal
                        bestSum = sum
                        bestResVal = resVal
                        bestDiamonds = diaHits
                    }
                }

                fun dfs(len: Int, visitedMask: Long, prevVal: Long, sum: Long, diaHits: Int, maxTile: Long) {
                    if (len >= 2) {
                        evalChain(len, visitedMask, sum, diaHits, maxTile)
                    }
                    if (len >= maxDepth || nodeBudget <= 0) return

                    val cr = pathR[len - 1]
                    val cc = pathC[len - 1]

                    val nextR = IntArray(8)
                    val nextC = IntArray(8)
                    val nextPrio = IntArray(8)
                    var nCnt = 0

                    for (dr in -1..1) {
                        val nr = cr + dr
                        if (nr !in 0 until ROWS) continue
                        for (dc in -1..1) {
                            if (dr == 0 && dc == 0) continue
                            val nc = cc + dc
                            if (nc !in 0 until COLS) continue
                            val nid = nr * COLS + nc
                            if (((visitedMask ushr nid) and 1L) != 0L) continue
                            val nv = grid[nr][nc]
                            if (nv <= 0L) continue

                            val legal = if (len == 1) {
                                nv == prevVal
                            } else {
                                nv == prevVal || nv == prevVal * 2L
                            }
                            if (legal) {
                                nextR[nCnt] = nr
                                nextC[nCnt] = nc
                                var pr = if (nv == prevVal * 2L) 30 else 15
                                if (diamonds[nr][nc]) pr += 20
                                pr += nr
                                nextPrio[nCnt] = pr
                                nCnt++
                            }
                        }
                    }

                    for (i in 1 until nCnt) {
                        val tr = nextR[i]; val tc = nextC[i]; val tp = nextPrio[i]
                        var j = i - 1
                        while (j >= 0 && nextPrio[j] < tp) {
                            nextR[j + 1] = nextR[j]; nextC[j + 1] = nextC[j]; nextPrio[j + 1] = nextPrio[j]
                            j--
                        }
                        nextR[j + 1] = tr; nextC[j + 1] = tc; nextPrio[j + 1] = tp
                    }

                    for (i in 0 until nCnt) {
                        if (nodeBudget <= 0) break
                        nodeBudget--
                        val nr = nextR[i]; val nc = nextC[i]
                        val nv = grid[nr][nc]
                        val nid = nr * COLS + nc
                        pathR[len] = nr
                        pathC[len] = nc
                        dfs(
                            len + 1,
                            visitedMask or (1L shl nid),
                            nv,
                            sum + nv,
                            diaHits + if (diamonds[nr][nc]) 1 else 0,
                            maxOf(maxTile, nv)
                        )
                    }
                }

                pathR[0] = sr
                pathC[0] = sc
                val startId = sr * COLS + sc
                dfs(1, 1L shl startId, startVal, startVal, if (diamonds[sr][sc]) 1 else 0, startVal)
            }
        }

        val chosen = bestCells ?: return null
        val pts = chosen.map { (r, c) ->
            Pair(gridRect.left + (c + 0.5f) * cw, gridRect.top + (r + 0.5f) * ch)
        }
        return ChainMove(chosen, pts, bestStartVal, bestSum, bestResVal, bestDiamonds, bestScore)
    }
}
EOF

git add .
git commit -m "Release LinkAuto v1.1: whole-number template OCR at step=1, achromatic text filter, safe clustering"
git push origin main
echo "✅ Đã đẩy LinkAuto v1.1 lên GitHub!"

