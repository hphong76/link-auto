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
            NotificationChannel(chId, "LinkAuto v1.1 Service", NotificationManager.IMPORTANCE_LOW)
        )
        val notif = Notification.Builder(this, chId)
            .setContentTitle("LinkAuto v1.1 • 2248 AI")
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
            text = "🔷 LINK AUTO v1.1 • 2248 AI (Kéo di chuyển)"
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
                updateStatus("LinkAuto v1.1 đang tự chơi 2248...")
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
            y = 28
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
            updateStatus("⚠ Chưa bật Dịch vụ Hỗ trợ (LinkAuto v1.1)!")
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
