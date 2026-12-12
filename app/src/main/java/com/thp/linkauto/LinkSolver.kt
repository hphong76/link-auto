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

    private data class RawCell(
        val r: Int,
        val c: Int,
        val bgR: Int,
        val bgG: Int,
        val bgB: Int,
        val charCount: Int,
        val ocrVal: Long,
        val ocrConf: Float,
        val hasDiamond: Boolean
    )

    private data class KnownColor(
        val value: Long,
        val charCount: Int,
        val r: Int,
        val g: Int,
        val b: Int
    )

    // Bảng màu chuẩn từ chính game 2248 (chỉ làm điểm phụ khi khớp số lượng chữ số)
    private val KNOWN_COLORS = arrayOf(
        KnownColor(2L, 1, 155, 114, 207),
        KnownColor(4L, 1, 132, 182, 232),
        KnownColor(8L, 1, 98, 168, 142),
        KnownColor(16L, 2, 212, 125, 68),
        KnownColor(32L, 2, 206, 106, 133),
        KnownColor(64L, 2, 232, 190, 74)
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

    // Tự động nhận diện khung lưới 5x8 trên nền tối của game 2248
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

        // Tìm tất cả các dải ngang (mỗi hàng gạch là 1 dải)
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

        // Chọn đúng 8 dải liên tiếp có chiều cao đều nhau nhất (lưới 8 hàng)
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

        // Quét ngang trong các dải gạch để khóa chính xác mép trái/phải của 5 cột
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

        // Nới nhẹ 1 nửa khe hở ra 4 phía để tâm mỗi ô (c + 0.5) * cw trùng khít tâm gạch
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

        // Lấy trung vị 18 điểm vành trong ô (bỏ qua góc trên-phải nơi đặt icon kim cương 💎)
        val ringPts = arrayOf(
            Pair(0.18f, 0.18f), Pair(0.34f, 0.18f), Pair(0.50f, 0.18f),
            Pair(0.18f, 0.35f), Pair(0.18f, 0.50f), Pair(0.18f, 0.68f),
            Pair(0.18f, 0.82f), Pair(0.35f, 0.82f), Pair(0.50f, 0.82f),
            Pair(0.65f, 0.82f), Pair(0.82f, 0.82f), Pair(0.82f, 0.66f),
            Pair(0.82f, 0.50f), Pair(0.24f, 0.24f), Pair(0.24f, 0.76f),
            Pair(0.76f, 0.76f), Pair(0.45f, 0.22f), Pair(0.55f, 0.78f)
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

        // Kiểm tra góc trên-phải xem có viên kim cương xanh sáng hay không
        var cyanHits = 0
        for (iy in 0..3) {
            val py = (cTop + ch * (0.12f + iy * 0.055f)).toInt()
            for (ix in 0..3) {
                val px = (cLeft + cw * (0.68f + ix * 0.06f)).toInt()
                val p = pxAt(px, py)
                val pr = Color.red(p); val pg = Color.green(p); val pb = Color.blue(p)
                if (pb > 180 && pg > 160 && pb - pr > 60 && colorDiff(pr, pg, pb, bgR, bgG, bgB) > 55.0) {
                    cyanHits++
                }
            }
        }
        val hasDiamond = cyanHits >= 4

        // Quét vùng lõi chứa chữ số ở giữa ô
        val x0 = (cLeft + cw * 0.13f).toInt()
        val x1 = (cLeft + cw * 0.87f).toInt()
        val y0 = (cTop + ch * 0.24f).toInt()
        val y1 = (cTop + ch * 0.76f).toInt()
        val step = if (cw >= 140f) 2 else 1
        val mw = ((x1 - x0) / step) + 1
        val mh = ((y1 - y0) / step) + 1
        if (mw < 8 || mh < 8) {
            return RawCell(r, c, bgR, bgG, bgB, 0, 0L, 0f, hasDiamond)
        }

        // Xác định chữ màu SÁNG (trắng) hay TỐI (đen như ô 64 vàng)
        var brightCnt = 0
        var darkCnt = 0
        for (gy in (mh / 4)..(mh * 3 / 4)) {
            val py = y0 + gy * step
            for (gx in 0 until mw) {
                val px = x0 + gx * step
                val p = pxAt(px, py)
                val lum = pixelLum(p)
                val diff = colorDiff(Color.red(p), Color.green(p), Color.blue(p), bgR, bgG, bgB)
                if (diff > 55.0) {
                    if (lum > bgLum + 35.0) brightCnt++
                    else if (lum < bgLum - 35.0) darkCnt++
                }
            }
        }
        val textIsDark = darkCnt > brightCnt * 1.4 && darkCnt >= 10

        val mask = BooleanArray(mw * mh)
        for (gy in 0 until mh) {
            val py = y0 + gy * step
            val rowOff = gy * mw
            for (gx in 0 until mw) {
                // Tránh dính góc trên-phải nếu có kim cương
                if (hasDiamond && gx > mw * 0.74f && gy < mh * 0.26f) continue
                val px = x0 + gx * step
                val p = pxAt(px, py)
                val lum = pixelLum(p)
                val diff = colorDiff(Color.red(p), Color.green(p), Color.blue(p), bgR, bgG, bgB)
                val match = if (textIsDark) {
                    diff > 52.0 && lum < bgLum - 32.0
                } else {
                    diff > 52.0 && lum > bgLum + 32.0
                }
                if (match) mask[rowOff + gx] = true
            }
        }

        // Tìm các cụm chữ số tách biệt theo 8-liên thông (bước +-1 để không dính 2 số cạnh nhau)
        data class GlyphBox(val minX: Int, val maxX: Int, val minY: Int, val maxY: Int)
        val boxes = ArrayList<GlyphBox>(6)
        val visited = BooleanArray(mw * mh)
        val queue = IntArray(mw * mh)

        val minH = (mh * 0.24f).toInt().coerceAtLeast(5)
        val maxH = (mh * 0.88f).toInt()
        val minArea = (minH * 2).coerceAtLeast(8)

        for (i in mask.indices) {
            if (!mask[i] || visited[i]) continue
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

                for (dy in -1..1) {
                    val ny = gy + dy
                    if (ny !in 0 until mh) continue
                    val nRow = ny * mw
                    for (dx in -1..1) {
                        val nx = gx + dx
                        if (nx !in 0 until mw) continue
                        val ni = nRow + nx
                        if (mask[ni] && !visited[ni]) {
                            visited[ni] = true
                            queue[qt++] = ni
                        }
                    }
                }
            }
            val gh = gMaxY - gMinY + 1
            val gw = gMaxX - gMinX + 1
            if (qt >= minArea && gh in minH..maxH && gw >= 2) {
                boxes.add(GlyphBox(gMinX, gMaxX, gMinY, gMaxY))
            }
        }

        if (boxes.isEmpty()) {
            return RawCell(r, c, bgR, bgG, bgB, 0, 0L, 0f, hasDiamond)
        }

        // Lọc bỏ nhiễu lệch hàng dọc quá xa so với chiều cao chữ chính
        val maxBoxH = boxes.maxOf { it.maxY - it.minY + 1 }
        val filtered = boxes.filter { (it.maxY - it.minY + 1) >= maxBoxH * 0.62f }.sortedBy { it.minX }

        val sb = StringBuilder()
        var scoreSum = 0f
        for (b in filtered) {
            val (ch, sc) = DigitOcr.classifyGlyph(mask, mw, b.minX, b.maxX, b.minY, b.maxY)
            sb.append(ch)
            scoreSum += sc.coerceAtLeast(0f)
        }
        val avgScore = if (filtered.isNotEmpty()) scoreSum / filtered.size else 0f
        val (parsedVal, parseWeight) = DigitOcr.parsePowerOf2(sb.toString())
        val finalConf = if (parsedVal > 0L) (avgScore * parseWeight).coerceIn(0.1f, 1.5f) else 0f

        return RawCell(r, c, bgR, bgG, bgB, filtered.size, parsedVal, finalConf, hasDiamond)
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

        // Gom cụm các ô cùng màu nền + cùng số lượng chữ số để bỏ phiếu đồng thuận (chống đọc lỗi lẻ)
        val clusters = ArrayList<MutableList<RawCell>>()
        for (cell in rawList) {
            var matched: MutableList<RawCell>? = null
            for (cl in clusters) {
                val rep = cl[0]
                if (rep.charCount == cell.charCount &&
                    rgbDist(rep.bgR, rep.bgG, rep.bgB, cell.bgR, cell.bgG, cell.bgB) < 22.0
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
            for (cell in cl) {
                sr += cell.bgR; sg += cell.bgG; sb += cell.bgB
                if (cell.ocrVal > 0L) {
                    votes[cell.ocrVal] = (votes[cell.ocrVal] ?: 0f) + (0.6f + cell.ocrConf)
                }
            }
            val avgR = (sr / cl.size).toInt()
            val avgG = (sg / cl.size).toInt()
            val avgB = (sb / cl.size).toInt()
            val cCount = cl[0].charCount

            // Thêm phiếu hỗ trợ nhẹ từ bảng màu gốc 2..64 nếu khớp cả màu lẫn số chữ số
            for (kc in KNOWN_COLORS) {
                if (kc.charCount == cCount && rgbDist(avgR, avgG, avgB, kc.r, kc.g, kc.b) < 38.0) {
                    votes[kc.value] = (votes[kc.value] ?: 0f) + 1.15f
                }
            }

            val bestVal = votes.maxByOrNull { it.value }?.key ?: 0L
            for (cell in cl) {
                val v = if (bestVal > 0L) bestVal else cell.ocrVal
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

                // Bỏ qua nhanh nếu không có ô kề nào bằng startVal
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

                    // Kiểm tra xem ô kết quả có đứng cạnh ô cùng số (hoặc gấp đôi) để nối tiếp lượt sau không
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

                    // Thưởng nếu tổng chuỗi khít đẹp với lũy thừa của 2 (không phí gạch)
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

                    // Thu thập hàng xóm hợp lệ, ưu tiên ăn ô tăng bậc hoặc ăn kim cương trước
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

                    // Sắp xếp ưu tiên nhanh (insertion sort trên tối đa 8 phần tử)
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
