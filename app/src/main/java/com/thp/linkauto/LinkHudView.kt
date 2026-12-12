package com.thp.linkauto

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.view.View
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

class LinkHudView(context: Context) : View(context) {

    private var gridRect = RectF()
    private var scan: BoardScan? = null
    private var move: ChainMove? = null
    private var banner: String = ""

    private val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(85, 90, 225, 255)
        style = Paint.Style.STROKE
        strokeWidth = 2f
    }
    private val badgeBgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(195, 10, 16, 28)
        style = Paint.Style.FILL
    }
    private val badgeTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(175, 245, 255)
        textSize = 22f
        isFakeBoldText = true
        textAlign = Paint.Align.CENTER
    }
    private val pathGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(120, 60, 255, 190)
        style = Paint.Style.STROKE
        strokeWidth = 22f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val pathLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(90, 255, 195)
        style = Paint.Style.STROKE
        strokeWidth = 9f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val nodeFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(18, 28, 44)
        style = Paint.Style.FILL
    }
    private val nodeStrokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(110, 255, 200)
        style = Paint.Style.STROKE
        strokeWidth = 4.5f
    }
    private val stepTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textSize = 24f
        isFakeBoldText = true
        textAlign = Paint.Align.CENTER
    }
    private val arrowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(255, 225, 85)
        style = Paint.Style.FILL
    }
    private val pillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(230, 14, 22, 36)
        style = Paint.Style.FILL
    }

    fun updateAnalysis(gridRect: RectF, scan: BoardScan?, move: ChainMove?, banner: String = "") {
        this.gridRect = RectF(gridRect)
        this.scan = scan
        this.move = move
        this.banner = banner
        postInvalidate()
    }

    fun clearAnalysis() {
        this.scan = null
        this.move = null
        this.banner = ""
        postInvalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val sc = scan ?: return
        if (gridRect.width() < 80f || gridRect.height() < 80f) return

        val cw = gridRect.width() / LinkSolver.COLS
        val ch = gridRect.height() / LinkSolver.ROWS

        // 1. Vẽ lưới 5x8 và nhãn số tool vừa nhận diện ở góc trên-trái mỗi ô để kiểm chứng trực tiếp
        for (r in 0 until LinkSolver.ROWS) {
            for (c in 0 until LinkSolver.COLS) {
                val l = gridRect.left + c * cw
                val t = gridRect.top + r * ch
                canvas.drawRect(l, t, l + cw, t + ch, gridPaint)

                val v = sc.grid[r][c]
                val txt = DigitOcr.formatValue(v)
                val tw = badgeTextPaint.measureText(txt)
                val bx = l + 8f + tw / 2f + 6f
                val by = t + 26f
                canvas.drawRoundRect(
                    RectF(bx - tw / 2f - 8f, by - 20f, bx + tw / 2f + 8f, by + 6f),
                    8f, 8f, badgeBgPaint
                )
                badgeTextPaint.color = if (v > 0L) Color.rgb(170, 245, 255) else Color.rgb(255, 110, 110)
                canvas.drawText(txt, bx, by, badgeTextPaint)
            }
        }

        // 2. Vẽ đường nối chuỗi tối ưu kèm số thứ tự 1 -> 2 -> 3...
        move?.let { mv ->
            if (mv.points.size >= 2) {
                val path = Path()
                path.moveTo(mv.points[0].first, mv.points[0].second)
                for (i in 1 until mv.points.size) {
                    path.lineTo(mv.points[i].first, mv.points[i].second)
                }
                canvas.drawPath(path, pathGlowPaint)
                canvas.drawPath(path, pathLinePaint)

                // Mũi tên ở đoạn cuối
                val pPrev = mv.points[mv.points.size - 2]
                val pLast = mv.points.last()
                val angle = atan2((pLast.second - pPrev.second).toDouble(), (pLast.first - pPrev.first).toDouble())
                val headLen = 28f
                val arrow = Path().apply {
                    moveTo(pLast.first, pLast.second)
                    lineTo(
                        (pLast.first - headLen * cos(angle - Math.PI / 6.0)).toFloat(),
                        (pLast.second - headLen * sin(angle - Math.PI / 6.0)).toFloat()
                    )
                    lineTo(
                        (pLast.first - headLen * cos(angle + Math.PI / 6.0)).toFloat(),
                        (pLast.second - headLen * sin(angle + Math.PI / 6.0)).toFloat()
                    )
                    close()
                }
                canvas.drawPath(arrow, arrowPaint)

                // Vòng tròn đánh số bước trên từng ô
                for (i in mv.points.indices) {
                    val (px, py) = mv.points[i]
                    val isEnd = i == mv.points.lastIndex
                    nodeStrokePaint.color = if (isEnd) Color.rgb(255, 225, 85) else Color.rgb(110, 255, 200)
                    canvas.drawCircle(px, py, 20f, nodeFillPaint)
                    canvas.drawCircle(px, py, 20f, nodeStrokePaint)
                    stepTextPaint.color = if (isEnd) Color.rgb(255, 230, 95) else Color.WHITE
                    canvas.drawText("${i + 1}", px, py + 8f, stepTextPaint)
                }

                // Nhãn kết quả gộp ngay trên ô đích
                val tag = "★ → ${DigitOcr.formatValue(mv.resultVal)} (${mv.cells.size} ô)"
                val tw = stepTextPaint.measureText(tag)
                val pillY = (pLast.second - 48f).coerceAtLeast(gridRect.top + 28f)
                val pill = RectF(pLast.first - tw / 2f - 16f, pillY - 22f, pLast.first + tw / 2f + 16f, pillY + 14f)
                canvas.drawRoundRect(pill, 12f, 12f, pillPaint)
                stepTextPaint.color = Color.rgb(255, 230, 100)
                canvas.drawText(tag, pLast.first, pillY + 4f, stepTextPaint)
            }
        }

        // 3. Thanh chú thích dưới lưới
        val mvDesc = if (move != null) {
            "Nối ${move!!.cells.size} ô → ${DigitOcr.formatValue(move!!.resultVal)}"
        } else {
            "Đọc được ${sc.validCells}/40 ô"
        }
        val legend = if (banner.isNotEmpty()) "$banner | $mvDesc" else mvDesc
        val lw = stepTextPaint.measureText(legend)
        val ly = (gridRect.bottom + 36f).coerceAtMost(height - 30f)
        canvas.drawRoundRect(
            RectF(gridRect.centerX() - lw / 2f - 18f, ly - 24f, gridRect.centerX() + lw / 2f + 18f, ly + 12f),
            12f, 12f, pillPaint
        )
        stepTextPaint.color = Color.rgb(225, 245, 255)
        canvas.drawText(legend, gridRect.centerX(), ly + 2f, stepTextPaint)
    }
}
