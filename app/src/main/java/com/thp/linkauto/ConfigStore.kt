package com.thp.linkauto

import android.content.Context
import android.graphics.RectF

class ConfigStore(context: Context) {
    private val prefs = context.getSharedPreferences("linkauto_prefs", Context.MODE_PRIVATE)

    var gridRect: RectF
        get() = RectF(
            prefs.getFloat("g_l", 36f),
            prefs.getFloat("g_t", 280f),
            prefs.getFloat("g_r", 1044f),
            prefs.getFloat("g_b", 1960f)
        )
        set(r) {
            prefs.edit()
                .putFloat("g_l", r.left)
                .putFloat("g_t", r.top)
                .putFloat("g_r", r.right)
                .putFloat("g_b", r.bottom)
                .apply()
        }

    var swipeMsPerStep: Long
        get() = prefs.getLong("swipe_ms_step", 135L)
        set(v) { prefs.edit().putLong("swipe_ms_step", v.coerceIn(70L, 280L)).apply() }

    var postMoveDelayMs: Long
        get() = prefs.getLong("post_move_delay", 500L)
        set(v) { prefs.edit().putLong("post_move_delay", v.coerceIn(220L, 1400L)).apply() }

    var preferLongChain: Boolean
        get() = prefs.getBoolean("prefer_long_chain", false)
        set(v) { prefs.edit().putBoolean("prefer_long_chain", v).apply() }

    var autoSyncGrid: Boolean
        get() = prefs.getBoolean("auto_sync_grid", true)
        set(v) { prefs.edit().putBoolean("auto_sync_grid", v).apply() }

    var hudEnabled: Boolean
        get() = prefs.getBoolean("hud_enabled", true)
        set(v) { prefs.edit().putBoolean("hud_enabled", v).apply() }
}
