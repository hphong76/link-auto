package com.thp.linkauto

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.view.accessibility.AccessibilityEvent

class LinkAutoService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: LinkAutoService? = null
        @Volatile
        var lastResult: String = "NONE"
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    override fun onDestroy() {
        super.onDestroy()
        if (instance === this) instance = null
    }

    fun performChainSwipe(
        points: List<Pair<Float, Float>>,
        msPerStep: Long = 135L,
        holdMs: Long = 130L,
        onFinished: (() -> Unit)? = null
    ): Boolean {
        if (points.size < 2) {
            onFinished?.invoke()
            return false
        }

        val movePath = Path()
        val p0x = points[0].first.coerceAtLeast(4f)
        val p0y = points[0].second.coerceAtLeast(4f)
        movePath.moveTo(p0x, p0y)

        for (i in 1 until points.size) {
            val px = points[i].first.coerceAtLeast(4f)
            val py = points[i].second.coerceAtLeast(4f)
            movePath.lineTo(px, py)
        }

        val lastX = points.last().first.coerceAtLeast(4f)
        val lastY = points.last().second.coerceAtLeast(4f)
        val totalDur = ((points.size - 1) * msPerStep + 140L).coerceIn(280L, 2800L)

        val swipeStroke = GestureDescription.StrokeDescription(movePath, 0L, totalDur, true)
        val swipeGesture = GestureDescription.Builder().addStroke(swipeStroke).build()

        return dispatchGesture(swipeGesture, object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription?) {
                val holdPath = Path().apply { moveTo(lastX, lastY) }
                val holdStroke = swipeStroke.continueStroke(holdPath, 0L, holdMs.coerceIn(90L, 260L), false)
                val holdGesture = GestureDescription.Builder().addStroke(holdStroke).build()

                val okHold = dispatchGesture(holdGesture, object : GestureResultCallback() {
                    override fun onCompleted(gestureDescription: GestureDescription?) {
                        lastResult = "OK"
                        onFinished?.invoke()
                    }
                    override fun onCancelled(gestureDescription: GestureDescription?) {
                        lastResult = "CANCEL_HOLD"
                        onFinished?.invoke()
                    }
                }, null)
                if (!okHold) {
                    lastResult = "FAIL_HOLD"
                    onFinished?.invoke()
                }
            }

            override fun onCancelled(gestureDescription: GestureDescription?) {
                lastResult = "CANCEL_SWIPE"
                onFinished?.invoke()
            }
        }, null)
    }
}
