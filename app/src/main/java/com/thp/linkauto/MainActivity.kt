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
