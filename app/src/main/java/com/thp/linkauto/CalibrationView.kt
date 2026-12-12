package com.thp.linkauto

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.view.MotionEvent
import android.view.View
import kotlin.math.hypot

class CalibrationView(
    context: Context,
    initialGrid: RectF
) : View(context) {

    val gridRect = RectF(initialGrid)

    private val bgPaint = Paint().apply { color = Color.argb(115, 0, 0, 0) }
    private val strokePaint = Paint().apply {
        color = Color.rgb(0, 235, 160)
        style = Paint.Style.STROKE
        strokeWidth = 6f
    }
    private val linePaint = Paint().apply {
        color = Color.argb(180, 0, 235, 160)
        style = Paint.Style.STROKE
        strokeWidth = 2.5f
    }
    private val handlePaint = Paint().apply {
        color = Color.WHITE
        style = Paint.Style.FILL
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textSize = 32f
        isFakeBoldText = true
    }

    private var activeMode = 0
    private var lastX = 0f
    private var lastY = 0f

    fun setRect(r: RectF) {
        gridRect.set(r)
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), bgPaint)
        canvas.drawRect(gridRect, strokePaint)

        val cw = gridRect.width() / LinkSolver.COLS
        val ch = gridRect.height() / LinkSolver.ROWS
        for (c in 1 until LinkSolver.COLS) {
            val x = gridRect.left + c * cw
            canvas.drawLine(x, gridRect.top, x, gridRect.bottom, linePaint)
        }
        for (r in 1 until LinkSolver.ROWS) {
            val y = gridRect.top + r * ch
            canvas.drawLine(gridRect.left, y, gridRect.right, y, linePaint)
        }

        canvas.drawCircle(gridRect.right, gridRect.bottom, 28f, handlePaint)
        canvas.drawText("LƯỚI 5x8 (Kéo khung hoặc chấm trắng)", gridRect.left, (gridRect.top - 16f).coerceAtLeast(44f), textPaint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val x = event.x
        val y = event.y
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                activeMode = when {
                    hypot(x - gridRect.right, y - gridRect.bottom) <= 80f -> 2
                    gridRect.contains(x, y) -> 1
                    else -> 0
                }
                lastX = x; lastY = y
                return activeMode != 0
            }
            MotionEvent.ACTION_MOVE -> {
                val dx = x - lastX
                val dy = y - lastY
                when (activeMode) {
                    1 -> gridRect.offset(dx, dy)
                    2 -> {
                        gridRect.right = (gridRect.right + dx).coerceAtLeast(gridRect.left + 260f)
                        gridRect.bottom = (gridRect.bottom + dy).coerceAtLeast(gridRect.top + 380f)
                    }
                }
                lastX = x; lastY = y
                invalidate()
                return activeMode != 0
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> activeMode = 0
        }
        return super.onTouchEvent(event)
    }
}
