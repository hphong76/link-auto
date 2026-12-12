#!/data/data/com.termux/files/usr/bin/bash
set -e
cd ~/linkauto

mkdir -p .github/workflows
mkdir -p app/src/main/java/com/thp/linkauto
mkdir -p app/src/main/res/values
mkdir -p app/src/main/res/xml

# 1. GitHub Actions workflow xuất file LinkAuto-v1.0.apk
cat << 'EOF' > .github/workflows/build.yml
name: Build LinkAuto v1.0 APK

on:
  push:
    branches: [ "main", "master" ]
  workflow_dispatch:

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4

      - name: Set up JDK 17
        uses: actions/setup-java@v5
        with:
          java-version: '17'
          distribution: 'temurin'

      - name: Setup Gradle
        uses: gradle/actions/setup-gradle@v4
        with:
          gradle-version: '8.7'

      - name: Build Debug APK
        run: gradle assembleDebug --no-daemon

      - name: Rename APK with version
        run: cp app/build/outputs/apk/debug/app-debug.apk app/build/outputs/apk/debug/LinkAuto-v1.0.apk

      - name: Upload APK
        uses: actions/upload-artifact@v4
        with:
          name: LinkAuto-v1.0-APK
          path: app/build/outputs/apk/debug/LinkAuto-v1.0.apk
EOF

# 2. Cấu hình Gradle
cat << 'EOF' > gradle.properties
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
EOF

cat << 'EOF' > settings.gradle.kts
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "LinkAuto"
include(":app")
EOF

cat << 'EOF' > build.gradle.kts
plugins {
    id("com.android.application") version "8.5.2" apply false
    id("org.jetbrains.kotlin.android") version "1.9.24" apply false
}
EOF

cat << 'EOF' > app/build.gradle.kts
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.thp.linkauto"
    compileSdk = 34

    defaultConfig {
        applicationId = "com.thp.linkauto"
        minSdk = 26
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
}
EOF

# 3. Manifest, Strings & Accessibility Config
cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PROJECTION" />
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />

    <application
        android:allowBackup="true"
        android:label="@string/app_name"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar">

        <activity
            android:name=".MainActivity"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>

        <service
            android:name=".OverlayService"
            android:exported="false"
            android:foregroundServiceType="mediaProjection" />

        <service
            android:name=".LinkAutoService"
            android:exported="true"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/accessibility_service_config" />
        </service>
    </application>
</manifest>
EOF

cat << 'EOF' > app/src/main/res/values/strings.xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="app_name">LinkAuto v1.0</string>
    <string name="acc_desc">Dịch vụ tự động vuốt nối chuỗi số 2248 cho LinkAuto v1.0.</string>
</resources>
EOF

cat << 'EOF' > app/src/main/res/xml/accessibility_service_config.xml
<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:accessibilityFlags="flagDefault"
    android:canPerformGestures="true"
    android:description="@string/acc_desc"
    android:notificationTimeout="100" />
EOF

# 4. ConfigStore.kt — Lưu khung 5x8 và cấu hình vuốt
cat << 'EOF' > app/src/main/java/com/thp/linkauto/ConfigStore.kt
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
EOF

# 5. LinkAutoService.kt — Dịch vụ Hỗ trợ vuốt nối đa điểm liền mạch 8 hướng
cat << 'EOF' > app/src/main/java/com/thp/linkauto/LinkAutoService.kt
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
EOF

# 6. DigitOcr.kt — Bộ nhận diện chữ số thuần Kotlin (tự sinh mẫu 0-9, K, M, B, T ngay khi chạy)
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
EOF

# 7. LinkSolver.kt — Tự bắt khung 5x8 + đọc số 2 lớp (OCR + Đồng thuận màu) + AI tìm chuỗi nối 8 hướng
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
EOF

# 8. CalibrationView.kt — Kéo chỉnh tay khung lưới 5x8
cat << 'EOF' > app/src/main/java/com/thp/linkauto/CalibrationView.kt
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
EOF

# 9. LinkHudView.kt — Lớp phủ AI HUD xuyên cảm ứng vẽ số đã đọc ở từng ô + mũi tên nối chuỗi
cat << 'EOF' > app/src/main/java/com/thp/linkauto/LinkHudView.kt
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
EOF

# 10. OverlayService.kt — Thanh nổi điều khiển, Auto Soi không chớp & Auto treo máy chống kẹt
cat << 'EOF' > app/src/main/java/com/thp/linkauto/OverlayService.kt
package com.thp.linkauto

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.util.DisplayMetrics
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import kotlin.math.abs

class OverlayService : Service() {

    private lateinit var wm: WindowManager
    private lateinit var cfg: ConfigStore
    private val mainHandler = Handler(Looper.getMainLooper())

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var captureThread: HandlerThread? = null
    private var captureHandler: Handler? = null

    private var screenW = 1080
    private var screenH = 2400
    private var screenDpi = 420

    private val frameLock = Any()
    private var latestBitmap: Bitmap? = null
    private var lastFrameTick = 0L
    @Volatile private var frameSeq = 0L

    private val settledLock = Any()
    private var settledHudBitmap: Bitmap? = null

    private var barView: View? = null
    private var barParams: WindowManager.LayoutParams? = null
    private var hudView: LinkHudView? = null
    private var calibOverlay: View? = null
    private var statusText: TextView? = null
    private var btnAuto: Button? = null
    private var btnAutoSoi: Button? = null
    private var btnHud: Button? = null

    @Volatile private var autoRunning = false
    @Volatile private var autoSoiRunning = false
    @Volatile private var busyWorker = false

    private val failedMoves = mutableSetOf<Triple<Int, Int, Int>>()
    private var retryKey: Triple<Int, Int, Int>? = null
    private var consecutiveFails = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        cfg = ConfigStore(this)

        startForegroundNotif()
        initScreenMetrics()

        val resultCode = intent?.getIntExtra("resultCode", Activity.RESULT_CANCELED) ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data = intent?.getParcelableExtra<Intent>("data")

        if (resultCode == Activity.RESULT_OK && data != null) {
            setupMediaProjection(resultCode, data)
            showHudOverlay()
            showControlBar()
        } else {
            Toast.makeText(this, "Chưa cấp quyền ghi màn hình!", Toast.LENGTH_SHORT).show()
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun startForegroundNotif() {
        val chId = "linkauto_ch"
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(
            NotificationChannel(chId, "LinkAuto v1.0 Service", NotificationManager.IMPORTANCE_LOW)
        )
        val notif = Notification.Builder(this, chId)
            .setContentTitle("LinkAuto v1.0 • 2248 AI")
            .setContentText("Đang chạy thanh điều khiển nổi & AI HUD")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(202, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(202, notif)
        }
    }

    private fun initScreenMetrics() {
        screenDpi = resources.displayMetrics.densityDpi
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val b = wm.currentWindowMetrics.bounds
            screenW = b.width()
            screenH = b.height()
        } else {
            val dm = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(dm)
            screenW = dm.widthPixels
            screenH = dm.heightPixels
        }
    }

    private fun releaseMediaProjection() {
        try { virtualDisplay?.release() } catch (_: Exception) {}
        virtualDisplay = null
        try { imageReader?.close() } catch (_: Exception) {}
        imageReader = null
        try { mediaProjection?.stop() } catch (_: Exception) {}
        mediaProjection = null
        try { captureThread?.quitSafely() } catch (_: Exception) {}
        captureThread = null
        captureHandler = null
        synchronized(frameLock) {
            latestBitmap?.recycle()
            latestBitmap = null
        }
    }

    private fun setupMediaProjection(resultCode: Int, data: Intent) {
        releaseMediaProjection()
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val mp = mpm.getMediaProjection(resultCode, data)
        mediaProjection = mp

        captureThread = HandlerThread("LinkCaptureThread").apply { start() }
        captureHandler = Handler(captureThread!!.looper)

        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                if (mediaProjection === mp) {
                    autoRunning = false
                    autoSoiRunning = false
                    mainHandler.post { stopSelf() }
                }
            }
        }, captureHandler)

        imageReader = ImageReader.newInstance(screenW, screenH, PixelFormat.RGBA_8888, 2)
        imageReader?.setOnImageAvailableListener({ reader ->
            val img = try { reader.acquireLatestImage() } catch (_: Exception) { null } ?: return@setOnImageAvailableListener
            val now = System.currentTimeMillis()
            if (now - lastFrameTick < 45L) {
                img.close()
                return@setOnImageAvailableListener
            }
            lastFrameTick = now
            try {
                val plane = img.planes[0]
                val buf = plane.buffer
                val pixelStride = plane.pixelStride
                val rowStride = plane.rowStride
                val rowPadding = rowStride - pixelStride * screenW
                val rawBmp = Bitmap.createBitmap(
                    screenW + rowPadding / pixelStride,
                    screenH,
                    Bitmap.Config.ARGB_8888
                )
                rawBmp.copyPixelsFromBuffer(buf)
                val clean = Bitmap.createBitmap(rawBmp, 0, 0, screenW, screenH)
                if (clean !== rawBmp) rawBmp.recycle()

                synchronized(frameLock) {
                    latestBitmap?.recycle()
                    latestBitmap = clean
                    frameSeq++
                }
            } catch (_: Exception) {
            } finally {
                img.close()
            }
        }, captureHandler)

        virtualDisplay = mp.createVirtualDisplay(
            "LinkAutoCapture",
            screenW, screenH, screenDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            imageReader?.surface, null, captureHandler
        )
    }

    private fun getSnapshotCopy(): Bitmap? {
        synchronized(frameLock) {
            val b = latestBitmap ?: return null
            if (b.isRecycled) return null
            return b.copy(Bitmap.Config.ARGB_8888, false)
        }
    }

    private fun setSettledHudSnapshot(bmp: Bitmap?) {
        synchronized(settledLock) {
            settledHudBitmap?.recycle()
            settledHudBitmap = bmp
        }
    }

    private fun syncGridIfNeeded(snap: Bitmap): Boolean {
        if (!cfg.autoSyncGrid) return false
        val det = LinkSolver.autoDetectGrid(snap) ?: return false
        if (!LinkSolver.isLikely2248Board(snap, det)) return false
        val cur = cfg.gridRect
        val delta = maxOf(
            abs(det.left - cur.left),
            abs(det.top - cur.top),
            abs(det.right - cur.right),
            abs(det.bottom - cur.bottom)
        )
        if (delta > 12f) {
            cfg.gridRect = det
            failedMoves.clear()
            retryKey = null
            return true
        }
        return false
    }

    private fun barOverlapsGrid(): Boolean {
        val p = barParams ?: return false
        val h = barView?.height ?: 200
        val barTop = p.y.toFloat()
        val barBot = barTop + h
        return barBot > cfg.gridRect.top - 8f && barTop < cfg.gridRect.bottom + 8f
    }

    private fun captureCleanSnapshot(forceHideBar: Boolean = false): Bitmap? {
        val hideBar = forceHideBar || barOverlapsGrid()
        val latch = Object()
        var hidden = false
        mainHandler.post {
            hudView?.visibility = View.GONE
            if (hideBar) barView?.visibility = View.GONE
            synchronized(latch) { hidden = true; latch.notifyAll() }
        }
        synchronized(latch) { if (!hidden) latch.wait(120L) }

        val seqAfter = frameSeq
        Thread.sleep(55L)
        var waited = 0
        while (frameSeq == seqAfter && waited < 180) {
            Thread.sleep(20L)
            waited += 20
        }
        return getSnapshotCopy()
    }

    private fun captureStableCleanSnapshot(): Bitmap? {
        var prev = captureCleanSnapshot(forceHideBar = false) ?: return null
        for (i in 0 until 2) {
            Thread.sleep(135L)
            val curr = getSnapshotCopy() ?: return prev
            if (LinkSolver.isFrameStable(prev, curr, cfg.gridRect)) {
                prev.recycle()
                return curr
            }
            prev.recycle()
            prev = curr
        }
        return prev
    }

    private fun updateKeepScreenOn() {
        mainHandler.post {
            val v = barView ?: return@post
            val p = barParams ?: return@post
            val keep = autoRunning || autoSoiRunning
            val newFlags = if (keep) {
                p.flags or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            } else {
                p.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON.inv()
            }
            if (newFlags != p.flags) {
                p.flags = newFlags
                try { wm.updateViewLayout(v, p) } catch (_: Exception) {}
            }
        }
    }

    private fun updateStatus(msg: String) {
        mainHandler.post { statusText?.text = msg }
    }

    private fun showHudOverlay() {
        if (hudView != null) return
        val hud = LinkHudView(this).apply {
            visibility = if (cfg.hudEnabled) View.VISIBLE else View.GONE
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        hudView = hud
        wm.addView(hud, params)
    }

    private fun showControlBar() {
        if (barView != null) return

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(12, 10, 12, 10)
            background = GradientDrawable().apply {
                setColor(Color.argb(238, 14, 18, 30))
                cornerRadius = 22f
                setStroke(3, Color.rgb(80, 235, 255))
            }
        }

        val header = TextView(this).apply {
            text = "🔷 LINK AUTO v1.0 • 2248 AI (Kéo di chuyển)"
            setTextColor(Color.rgb(95, 240, 255))
            textSize = 11f
        }
        statusText = TextView(this).apply {
            text = "Bấm 🎯 TỰ CĂN khi vào bàn 2248 rồi bấm SOI / AUTO."
            setTextColor(Color.rgb(225, 240, 255))
            textSize = 11f
        }

        val row1 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 7, 0, 0)
        }
        val row2 = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, 5, 0, 0)
        }

        fun makeBtn(label: String, bgColor: Int, onClick: () -> Unit): Button {
            return Button(this).apply {
                text = label
                textSize = 9.5f
                setTextColor(Color.WHITE)
                setPadding(10, 5, 10, 5)
                minWidth = 0
                minimumWidth = 0
                minHeight = 0
                minimumHeight = 0
                background = GradientDrawable().apply {
                    setColor(bgColor)
                    cornerRadius = 12f
                }
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply { setMargins(3, 0, 3, 0) }
                setOnClickListener { onClick() }
            }
        }

        btnAuto = makeBtn("▶ AUTO", Color.rgb(24, 150, 95)) {
            autoRunning = !autoRunning
            if (autoRunning) {
                autoSoiRunning = false
                btnAutoSoi?.text = "👁 A-SOI"
                btnAuto?.text = "⏹ DỪNG"
                setSettledHudSnapshot(null)
                failedMoves.clear()
                retryKey = null
                consecutiveFails = 0
                updateKeepScreenOn()
                updateStatus("LinkAuto v1.0 đang tự chơi 2248...")
                runAutoLoop()
            } else {
                btnAuto?.text = "▶ AUTO"
                updateKeepScreenOn()
                updateStatus("Đã dừng AUTO.")
            }
        }

        btnAutoSoi = makeBtn("👁 A-SOI", Color.rgb(138, 68, 205)) {
            autoSoiRunning = !autoSoiRunning
            if (autoSoiRunning) {
                autoRunning = false
                btnAuto?.text = "▶ AUTO"
                btnAutoSoi?.text = "⏹ A-SOI"
                cfg.hudEnabled = true
                btnHud?.text = "HUD"
                setSettledHudSnapshot(null)
                updateKeepScreenOn()
                updateStatus("👁 A-SOI không chớp: đang đọc 40 ô...")
                startAutoSoiWatcher()
            } else {
                btnAutoSoi?.text = "👁 A-SOI"
                setSettledHudSnapshot(null)
                updateKeepScreenOn()
                updateStatus("Đã tắt A-SOI.")
            }
        }

        val btnStep = makeBtn("1 NƯỚC", Color.rgb(42, 110, 190)) {
            if (!busyWorker) {
                autoSoiRunning = false
                btnAutoSoi?.text = "👁 A-SOI"
                setSettledHudSnapshot(null)
                executeSingleMove(isAuto = false)
            }
        }

        val btnScan = makeBtn("SOI", Color.rgb(75, 95, 165)) {
            if (!busyWorker) analyzeAndDrawHud("SOI")
        }

        val btnAutoCalib = makeBtn("🎯 TỰ CĂN", Color.rgb(210, 115, 25)) {
            if (!busyWorker) runQuickAutoCalibrate()
        }

        val btnCalib = makeBtn("KHUNG", Color.rgb(165, 110, 30)) {
            autoRunning = false
            autoSoiRunning = false
            btnAuto?.text = "▶ AUTO"
            btnAutoSoi?.text = "👁 A-SOI"
            setSettledHudSnapshot(null)
            updateKeepScreenOn()
            openCalibration()
        }

        btnHud = makeBtn(if (cfg.hudEnabled) "HUD" else "ẨN", Color.rgb(25, 130, 155)) {
            val next = !cfg.hudEnabled
            cfg.hudEnabled = next
            btnHud?.text = if (next) "HUD" else "ẨN"
            hudView?.visibility = if (next) View.VISIBLE else View.GONE
            if (!next) {
                hudView?.clearAnalysis()
                if (autoSoiRunning) {
                    autoSoiRunning = false
                    btnAutoSoi?.text = "👁 A-SOI"
                    setSettledHudSnapshot(null)
                    updateKeepScreenOn()
                }
            }
        }

        val btnClose = makeBtn("X", Color.rgb(185, 42, 48)) {
            autoRunning = false
            autoSoiRunning = false
            stopSelf()
        }

        row1.addView(btnAuto)
        row1.addView(btnAutoSoi)
        row1.addView(btnStep)
        row1.addView(btnScan)

        row2.addView(btnAutoCalib)
        row2.addView(btnCalib)
        row2.addView(btnHud)
        row2.addView(btnClose)

        root.addView(header)
        root.addView(statusText)
        root.addView(row1)
        root.addView(row2)

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 20
            y = 75
        }

        var dX = 0f; var dY = 0f
        var sX = 0; var sY = 0
        header.setOnTouchListener { _, ev ->
            when (ev.action) {
                MotionEvent.ACTION_DOWN -> {
                    sX = params.x; sY = params.y
                    dX = ev.rawX; dY = ev.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    params.x = sX + (ev.rawX - dX).toInt()
                    params.y = sY + (ev.rawY - dY).toInt()
                    wm.updateViewLayout(root, params)
                    true
                }
                else -> false
            }
        }

        barView = root
        barParams = params
        wm.addView(root, params)
    }

    private fun runQuickAutoCalibrate() {
        autoRunning = false
        autoSoiRunning = false
        btnAuto?.text = "▶ AUTO"
        btnAutoSoi?.text = "👁 A-SOI"
        setSettledHudSnapshot(null)
        updateKeepScreenOn()

        busyWorker = true
        updateStatus("🎯 Đang tự nhận diện lưới 5x8...")
        Thread {
            try {
                val snap = captureCleanSnapshot(forceHideBar = true)
                if (snap == null) {
                    updateStatus("⚠ Chưa chụp được màn hình game.")
                    return@Thread
                }
                val det = LinkSolver.autoDetectGrid(snap)
                if (det == null) {
                    snap.recycle()
                    updateStatus("⚠ Không tự thấy lưới 5x8 — bấm KHUNG kéo tay nhé.")
                    return@Thread
                }
                cfg.gridRect = det
                val scan = LinkSolver.scanBoard(snap, cfg)
                val mv = LinkSolver.findBestChain(scan, cfg.gridRect, cfg.preferLongChain)
                snap.recycle()

                mainHandler.post {
                    cfg.hudEnabled = true
                    btnHud?.text = "HUD"
                    hudView?.updateAnalysis(cfg.gridRect, scan, mv, "TỰ CĂN")
                    hudView?.visibility = View.VISIBLE
                    val mvTxt = if (mv != null) "Nối ${mv.cells.size} ô → ${DigitOcr.formatValue(mv.resultVal)}" else "Chưa thấy cặp"
                    updateStatus("✅ Đọc ${scan.validCells}/40 ô | $mvTxt")
                }
            } finally {
                mainHandler.post { barView?.visibility = View.VISIBLE }
                busyWorker = false
            }
        }.start()
    }

    private fun openCalibration() {
        if (calibOverlay != null) return
        hudView?.visibility = View.GONE
        hudView?.clearAnalysis()

        val container = FrameLayout(this)
        val calibView = CalibrationView(this, cfg.gridRect)
        container.addView(calibView)

        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 70)
        }

        val btnAutoSnap = Button(this).apply {
            text = "🎯 TỰ ĐO"
            setBackgroundColor(Color.rgb(215, 120, 25))
            setTextColor(Color.WHITE)
            setOnClickListener {
                Thread {
                    val hideLatch = Object()
                    var hidden = false
                    mainHandler.post {
                        container.visibility = View.GONE
                        barView?.visibility = View.GONE
                        synchronized(hideLatch) { hidden = true; hideLatch.notifyAll() }
                    }
                    synchronized(hideLatch) { if (!hidden) hideLatch.wait(120L) }
                    Thread.sleep(90L)
                    val snap = getSnapshotCopy()
                    val det = if (snap != null) LinkSolver.autoDetectGrid(snap) else null
                    snap?.recycle()

                    mainHandler.post {
                        container.visibility = View.VISIBLE
                        barView?.visibility = View.VISIBLE
                        if (det != null) {
                            calibView.setRect(det)
                            Toast.makeText(this@OverlayService, "🎯 Đã bắt khung 5x8! Chỉnh thêm nếu cần rồi bấm LƯU.", Toast.LENGTH_SHORT).show()
                        } else {
                            Toast.makeText(this@OverlayService, "Không tự bắt được khung, kéo tay giúp mình nhé.", Toast.LENGTH_SHORT).show()
                        }
                    }
                }.start()
            }
        }

        val btnSave = Button(this).apply {
            text = "✔ LƯU KHUNG"
            setBackgroundColor(Color.rgb(24, 155, 95))
            setTextColor(Color.WHITE)
            setOnClickListener {
                cfg.gridRect = calibView.gridRect
                closeCalibration()
                analyzeAndDrawHud("ĐÃ LƯU")
            }
        }

        val btnCancel = Button(this).apply {
            text = "✖ HỦY"
            setBackgroundColor(Color.rgb(175, 45, 45))
            setTextColor(Color.WHITE)
            setOnClickListener {
                closeCalibration()
                if (cfg.hudEnabled) hudView?.visibility = View.VISIBLE
            }
        }

        btnRow.addView(btnAutoSnap)
        btnRow.addView(btnSave)
        btnRow.addView(btnCancel)
        container.addView(
            btnRow,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            )
        )

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        calibOverlay = container
        wm.addView(container, params)
    }

    private fun closeCalibration() {
        calibOverlay?.let {
            try { wm.removeView(it) } catch (_: Exception) {}
            calibOverlay = null
        }
    }

    private fun analyzeAndDrawHud(banner: String) {
        busyWorker = true
        Thread {
            try {
                val snap = captureCleanSnapshot(forceHideBar = false)
                if (snap == null) {
                    updateStatus("⚠ Chưa có khung hình game, chạm nhẹ vào màn hình.")
                    return@Thread
                }
                val synced = syncGridIfNeeded(snap)
                val scan = LinkSolver.scanBoard(snap, cfg)
                val mv = LinkSolver.findBestChain(scan, cfg.gridRect, cfg.preferLongChain)
                snap.recycle()

                val msg = if (mv != null) {
                    "Đọc ${scan.validCells}/40 | Nối ${mv.cells.size} ô → ${DigitOcr.formatValue(mv.resultVal)}"
                } else {
                    "Đọc ${scan.validCells}/40 | Không thấy cặp nối!"
                }
                mainHandler.post {
                    barView?.visibility = View.VISIBLE
                    cfg.hudEnabled = true
                    btnHud?.text = "HUD"
                    hudView?.updateAnalysis(cfg.gridRect, scan, mv, if (synced) "BÁM KHUNG" else banner)
                    hudView?.visibility = View.VISIBLE
                    updateStatus(msg)
                }
            } finally {
                busyWorker = false
            }
        }.start()
    }

    private fun startAutoSoiWatcher() {
        Thread {
            performAutoSoiRefresh()

            while (autoSoiRunning && !autoRunning) {
                Thread.sleep(170L)
                if (!autoSoiRunning || autoRunning) break
                if (busyWorker) continue

                val live = getSnapshotCopy() ?: continue
                var changed = 0
                synchronized(settledLock) {
                    val ref = settledHudBitmap
                    changed = if (ref == null || ref.isRecycled) 999
                    else LinkSolver.countChangedSamples(ref, live, cfg.gridRect)
                }
                if (changed < 3) {
                    live.recycle()
                    continue
                }

                var prev = live
                var stableTicks = 0
                var guard = 0
                while (autoSoiRunning && !autoRunning && stableTicks < 2 && guard < 12) {
                    Thread.sleep(130L)
                    guard++
                    val cur = getSnapshotCopy() ?: break
                    val d = LinkSolver.countChangedSamples(prev, cur, cfg.gridRect)
                    prev.recycle()
                    prev = cur
                    if (d <= 1) stableTicks++ else stableTicks = 0
                }
                prev.recycle()

                if (autoSoiRunning && !autoRunning) {
                    performAutoSoiRefresh()
                }
            }
        }.start()
    }

    private fun performAutoSoiRefresh() {
        if (!autoSoiRunning || autoRunning) return
        busyWorker = true
        try {
            val snap = captureCleanSnapshot(forceHideBar = false)
            if (snap != null) {
                syncGridIfNeeded(snap)
                if (!LinkSolver.isLikely2248Board(snap, cfg.gridRect)) {
                    snap.recycle()
                    mainHandler.post {
                        barView?.visibility = View.VISIBLE
                        hudView?.clearAnalysis()
                    }
                    updateStatus("👁 Chờ quay lại bàn 2248...")
                    Thread.sleep(120L)
                    setSettledHudSnapshot(getSnapshotCopy())
                    return
                }

                val scan = LinkSolver.scanBoard(snap, cfg)
                val mv = LinkSolver.findBestChain(scan, cfg.gridRect, cfg.preferLongChain)
                snap.recycle()

                val msg = if (mv != null) {
                    val dia = if (mv.diamondHits > 0) " 💎" else ""
                    "👁 Nối ${mv.cells.size} ô → ${DigitOcr.formatValue(mv.resultVal)}$dia"
                } else {
                    "👁 Hết nước (Đọc ${scan.validCells}/40 ô)"
                }

                val drawLatch = Object()
                var drawn = false
                mainHandler.post {
                    barView?.visibility = View.VISIBLE
                    if (autoSoiRunning && cfg.hudEnabled) {
                        hudView?.updateAnalysis(cfg.gridRect, scan, mv, "AUTO SOI")
                        hudView?.visibility = View.VISIBLE
                    }
                    updateStatus(msg)
                    synchronized(drawLatch) { drawn = true; drawLatch.notifyAll() }
                }
                synchronized(drawLatch) { if (!drawn) drawLatch.wait(100L) }

                Thread.sleep(90L)
                setSettledHudSnapshot(getSnapshotCopy())
            }
        } finally {
            mainHandler.post { barView?.visibility = View.VISIBLE }
            busyWorker = false
        }
    }

    private fun runAutoLoop() {
        if (!autoRunning) return
        if (!busyWorker) executeSingleMove(isAuto = true)
    }

    private fun boardsEqual(a: Array<LongArray>, b: Array<LongArray>): Boolean {
        for (r in 0 until LinkSolver.ROWS) {
            for (c in 0 until LinkSolver.COLS) {
                if (a[r][c] != b[r][c]) return false
            }
        }
        return true
    }

    private fun executeSingleMove(isAuto: Boolean) {
        val acc = LinkAutoService.instance
        if (acc == null) {
            updateStatus("⚠ Chưa bật Dịch vụ Hỗ trợ (LinkAuto v1.0)!")
            autoRunning = false
            mainHandler.post { btnAuto?.text = "▶ AUTO" }
            updateKeepScreenOn()
            return
        }

        busyWorker = true
        Thread {
            var nextDelay = cfg.postMoveDelayMs
            try {
                val snap = if (isAuto) captureStableCleanSnapshot() else captureCleanSnapshot(forceHideBar = false)
                if (snap == null) {
                    updateStatus("⏳ Đang chờ khung hình game...")
                    nextDelay = 450L
                    return@Thread
                }

                syncGridIfNeeded(snap)
                if (!LinkSolver.isLikely2248Board(snap, cfg.gridRect)) {
                    snap.recycle()
                    updateStatus("⏸ Màn hình bị che / popup — tạm chờ...")
                    nextDelay = 1200L
                    return@Thread
                }

                val scan = LinkSolver.scanBoard(snap, cfg)
                snap.recycle()

                if (scan.validCells < 24) {
                    updateStatus("⚠ Chỉ đọc được ${scan.validCells}/40 ô — bấm 🎯 TỰ CĂN lại!")
                    nextDelay = 1200L
                    return@Thread
                }

                var mv = LinkSolver.findBestChain(scan, cfg.gridRect, cfg.preferLongChain, failedMoves)
                if (mv == null && failedMoves.isNotEmpty()) {
                    failedMoves.clear()
                    retryKey = null
                    mv = LinkSolver.findBestChain(scan, cfg.gridRect, cfg.preferLongChain)
                }

                if (mv == null) {
                    mainHandler.post {
                        if (cfg.hudEnabled) {
                            hudView?.updateAnalysis(cfg.gridRect, scan, null, "HẾT NƯỚC")
                            hudView?.visibility = View.VISIBLE
                        }
                    }
                    updateStatus("❌ Hết cặp nối (có thể dùng Búa / Đổi chỗ)!")
                    nextDelay = 1500L
                    return@Thread
                }

                val startId = mv.cells.first().let { it.first * LinkSolver.COLS + it.second }
                val endId = mv.cells.last().let { it.first * LinkSolver.COLS + it.second }
                val moveKey = Triple(startId, endId, mv.cells.size)
                val dia = if (mv.diamondHits > 0) " 💎" else ""
                val moveLabel = "${mv.cells.size} ô → ${DigitOcr.formatValue(mv.resultVal)}$dia"

                if (cfg.hudEnabled) {
                    mainHandler.post {
                        hudView?.updateAnalysis(cfg.gridRect, scan, mv, if (isAuto) "AUTO" else "1 NƯỚC")
                        hudView?.visibility = View.VISIBLE
                    }
                    Thread.sleep(if (isAuto) 110L else 220L)
                    mainHandler.post { hudView?.visibility = View.GONE }
                    Thread.sleep(50L)
                }

                val isSlowRetry = isAuto && retryKey == moveKey
                val stepMs = if (isSlowRetry) (cfg.swipeMsPerStep + 45L) else cfg.swipeMsPerStep
                val holdMs = if (isSlowRetry) 200L else 130L

                val latch = Object()
                var done = false
                mainHandler.post {
                    val ok = acc.performChainSwipe(mv.points, stepMs, holdMs) {
                        synchronized(latch) {
                            done = true
                            latch.notifyAll()
                        }
                    }
                    if (!ok) {
                        synchronized(latch) {
                            done = true
                            latch.notifyAll()
                        }
                    }
                }
                synchronized(latch) {
                    if (!done) latch.wait(3500L)
                }

                Thread.sleep(cfg.postMoveDelayMs.coerceAtLeast(300L))
                val afterSnap = captureCleanSnapshot(forceHideBar = false)
                if (afterSnap != null) {
                    val afterScan = LinkSolver.scanBoard(afterSnap, cfg)
                    val nextMv = LinkSolver.findBestChain(afterScan, cfg.gridRect, cfg.preferLongChain)
                    afterSnap.recycle()

                    if (!boardsEqual(scan.grid, afterScan.grid)) {
                        failedMoves.clear()
                        retryKey = null
                        consecutiveFails = 0
                        updateStatus("✅ Gộp $moveLabel")
                        if (!isAuto && cfg.hudEnabled) {
                            mainHandler.post {
                                hudView?.updateAnalysis(cfg.gridRect, afterScan, nextMv, "TIẾP")
                                hudView?.visibility = View.VISIBLE
                            }
                        }
                        nextDelay = 120L
                    } else {
                        consecutiveFails++
                        if (isAuto) {
                            if (retryKey != moveKey) {
                                retryKey = moveKey
                                updateStatus("↺ Chưa ăn $moveLabel — vuốt chậm lại...")
                                nextDelay = 180L
                            } else {
                                failedMoves.add(moveKey)
                                retryKey = null
                                updateStatus("↪ Bỏ chuỗi lỗi — chọn chuỗi khác...")
                                nextDelay = 180L
                            }
                            if (consecutiveFails >= 6) {
                                failedMoves.clear()
                                retryKey = null
                                consecutiveFails = 0
                                updateStatus("⏳ Tạm chờ ổn định (kiểm tra popup/khung)...")
                                nextDelay = 1500L
                            }
                        } else {
                            updateStatus("⚠ Vuốt chưa gộp ($moveLabel) — kiểm tra số trên HUD!")
                            if (cfg.hudEnabled) {
                                mainHandler.post {
                                    hudView?.updateAnalysis(cfg.gridRect, afterScan, nextMv, "CHƯA ĂN")
                                    hudView?.visibility = View.VISIBLE
                                }
                            }
                        }
                    }
                } else {
                    updateStatus("LinkAuto [${LinkAutoService.lastResult}] $moveLabel")
                }
            } finally {
                mainHandler.post { barView?.visibility = View.VISIBLE }
                busyWorker = false
            }

            if (isAuto && autoRunning) {
                mainHandler.postDelayed({ runAutoLoop() }, nextDelay)
            }
        }.start()
    }

    override fun onDestroy() {
        super.onDestroy()
        autoRunning = false
        autoSoiRunning = false
        setSettledHudSnapshot(null)
        closeCalibration()
        hudView?.let { try { wm.removeView(it) } catch (_: Exception) {} }
        barView?.let { try { wm.removeView(it) } catch (_: Exception) {} }
        releaseMediaProjection()
    }
}
EOF

# 11. MainActivity.kt — Màn hình cấp quyền & tinh chỉnh tốc độ
cat << 'EOF' > app/src/main/java/com/thp/linkauto/MainActivity.kt
package com.thp.linkauto

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast

class MainActivity : Activity() {

    private lateinit var cfg: ConfigStore
    private lateinit var tvOverlayStatus: TextView
    private lateinit var tvAccStatus: TextView

    companion object {
        private const val REQ_CAPTURE = 9101
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cfg = ConfigStore(this)

        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 100)
        }

        val scroll = ScrollView(this).apply {
            setBackgroundColor(Color.rgb(12, 16, 24))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(42, 56, 42, 64)
        }

        fun titleText(s: String) = TextView(this).apply {
            text = s
            textSize = 20f
            setTextColor(Color.rgb(95, 240, 255))
            setPadding(0, 0, 0, 12)
        }

        fun labelText(s: String) = TextView(this).apply {
            text = s
            textSize = 13.5f
            setTextColor(Color.rgb(215, 225, 240))
            setPadding(0, 16, 0, 4)
        }

        fun styledBtn(textStr: String, colorInt: Int, onClick: () -> Unit) = Button(this).apply {
            text = textStr
            setTextColor(Color.WHITE)
            textSize = 14f
            background = GradientDrawable().apply {
                setColor(colorInt)
                cornerRadius = 18f
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { setMargins(0, 10, 0, 10) }
            setOnClickListener { onClick() }
        }

        root.addView(titleText("🔷 LINK AUTO v1.0 • 2248 AI"))

        tvOverlayStatus = labelText("1. Quyền nổi Overlay: ...")
        root.addView(tvOverlayStatus)
        root.addView(styledBtn("Mở Cài Đặt Quyền Overlay", Color.rgb(42, 72, 120)) {
            startActivity(
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))
            )
        })

        tvAccStatus = labelText("2. Dịch vụ Hỗ trợ (LinkAuto v1.0): ...")
        root.addView(tvAccStatus)
        root.addView(styledBtn("Mở Cài Đặt Dịch Vụ Hỗ Trợ", Color.rgb(42, 72, 120)) {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        })

        val cbAutoSync = CheckBox(this).apply {
            text = "🎯 Tự bám khung 5x8 khi đổi màn hình / quảng cáo"
            isChecked = cfg.autoSyncGrid
            setTextColor(Color.rgb(120, 245, 210))
            textSize = 14f
            setPadding(0, 14, 0, 6)
            setOnCheckedChangeListener { _, checked -> cfg.autoSyncGrid = checked }
        }
        root.addView(cbAutoSync)

        val cbLongChain = CheckBox(this).apply {
            text = "🐍 Ưu tiên nối chuỗi dài tối đa (thay vì gom mốc to)"
            isChecked = cfg.preferLongChain
            setTextColor(Color.rgb(255, 225, 110))
            textSize = 14f
            setPadding(0, 6, 0, 12)
            setOnCheckedChangeListener { _, checked -> cfg.preferLongChain = checked }
        }
        root.addView(cbLongChain)

        val tvSwipe = labelText("Tốc độ vuốt mỗi ô: ${cfg.swipeMsPerStep} ms (vuốt trượt ô thì tăng)")
        val sbSwipe = SeekBar(this).apply {
            max = 210 // 70 -> 280
            progress = (cfg.swipeMsPerStep - 70L).toInt().coerceIn(0, 210)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, f: Boolean) {
                    val v = 70L + p
                    cfg.swipeMsPerStep = v
                    tvSwipe.text = "Tốc độ vuốt mỗi ô: $v ms (vuốt trượt ô thì tăng)"
                }
                override fun onStartTrackingTouch(s: SeekBar?) {}
                override fun onStopTrackingTouch(s: SeekBar?) {}
            })
        }
        root.addView(tvSwipe)
        root.addView(sbSwipe)

        val tvDelay = labelText("Độ trễ chờ gạch rơi sau mỗi lượt: ${cfg.postMoveDelayMs} ms")
        val sbDelay = SeekBar(this).apply {
            max = 1180 // 220 -> 1400
            progress = (cfg.postMoveDelayMs - 220L).toInt().coerceIn(0, 1180)
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar?, p: Int, f: Boolean) {
                    val v = 220L + p
                    cfg.postMoveDelayMs = v
                    tvDelay.text = "Độ trễ chờ gạch rơi sau mỗi lượt: $v ms"
                }
                override fun onStartTrackingTouch(s: SeekBar?) {}
                override fun onStopTrackingTouch(s: SeekBar?) {}
            })
        }
        root.addView(tvDelay)
        root.addView(sbDelay)

        root.addView(styledBtn("🚀 BẬT TOOL OVERLAY v1.0", Color.rgb(24, 155, 92)) {
            if (!Settings.canDrawOverlays(this)) {
                Toast.makeText(this, "Bật Quyền Overlay (mục 1) trước!", Toast.LENGTH_SHORT).show()
                return@styledBtn
            }
            if (LinkAutoService.instance == null) {
                Toast.makeText(this, "Bật Dịch vụ Hỗ trợ (mục 2) trước!", Toast.LENGTH_SHORT).show()
                return@styledBtn
            }
            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            @Suppress("DEPRECATION")
            startActivityForResult(mpm.createScreenCaptureIntent(), REQ_CAPTURE)
        })

        scroll.addView(root)
        setContentView(scroll)
    }

    override fun onResume() {
        super.onResume()
        val hasOverlay = Settings.canDrawOverlays(this)
        val hasAcc = LinkAutoService.instance != null
        tvOverlayStatus.text = "1. Quyền nổi Overlay: " + if (hasOverlay) "✅ ĐÃ BẬT" else "❌ CHƯA BẬT"
        tvAccStatus.text = "2. Dịch vụ Hỗ trợ (LinkAuto v1.0): " + if (hasAcc) "✅ ĐÃ BẬT" else "❌ CHƯA BẬT"
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_CAPTURE && resultCode == RESULT_OK && data != null) {
            val svc = Intent(this, OverlayService::class.java).apply {
                putExtra("resultCode", resultCode)
                putExtra("data", data)
            }
            startForegroundService(svc)
            moveTaskToBack(true)
        } else {
            Toast.makeText(this, "Bạn cần cho phép Ghi màn hình để tool đọc bàn cờ.", Toast.LENGTH_SHORT).show()
        }
    }
}
EOF

echo "✅ Đã tạo xong toàn bộ mã nguồn LinkAuto v1.0!"

