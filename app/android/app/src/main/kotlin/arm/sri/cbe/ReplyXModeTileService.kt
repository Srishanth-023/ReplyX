package arm.sri.cbe

import android.app.AlertDialog
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/**
 * Android Quick Settings tile opening a compact, monochrome Quick Access dialog
 * exposing all available ReplyX modes, actual operational status, and direct controls
 * without launching the main application.
 */
class ReplyXModeTileService : TileService() {

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onStartListening() {
        super.onStartListening()
        syncTile()
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun { showQuickAccessDialog() } else showQuickAccessDialog()
    }

    private fun showQuickAccessDialog() {
        val snapshot = try {
            AutomationState.evaluate(this)
        } catch (e: Exception) {
            AppLog.e(TAG, "failed to evaluate state", e)
            return
        }

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#0A0C12"))
            setPadding(dp(18), dp(18), dp(18), dp(14))
        }

        val dialogHolder = arrayOfNulls<AlertDialog>(1)

        fun render(snap: AutomationState.Snapshot) {
            container.removeAllViews()

            // Header row: title + status + primary toggle
            val headerRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
            }
            val titleCol = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            }
            titleCol.addView(
                TextView(this).apply {
                    text = "ReplyX Quick Access"
                    setTextColor(Color.parseColor("#F0F1F4"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
                    setTypeface(Typeface.DEFAULT_BOLD)
                }
            )
            titleCol.addView(
                TextView(this).apply {
                    text = snap.statusLabel
                    setTextColor(
                        when (snap.operationalStatus) {
                            AutomationState.OperationalStatus.OPERATIONAL -> Color.parseColor("#34C759")
                            AutomationState.OperationalStatus.PERMISSIONS_MISSING,
                            AutomationState.OperationalStatus.WHATSAPP_SETUP_REQUIRED -> Color.parseColor("#FF9F0A")
                            else -> Color.parseColor("#A0A5B1")
                        }
                    )
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                    setPadding(0, dp(2), 0, 0)
                }
            )
            headerRow.addView(titleCol)

            val toggleBtn = TextView(this).apply {
                val turningOn = snap.isEffectivelyPaused
                text = if (turningOn) "Turn on" else "Turn off"
                setTextColor(if (turningOn) Color.parseColor("#02030A") else Color.parseColor("#F0F1F4"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                setTypeface(Typeface.DEFAULT_BOLD)
                setPadding(dp(12), dp(8), dp(12), dp(8))
                background = pillDrawable(
                    fillColor = if (turningOn) Color.parseColor("#F0F1F4") else Color.parseColor("#1D2230"),
                    strokeColor = Color.parseColor("#2E3446"),
                )
                setOnClickListener {
                    AppExecutors.io.execute {
                        val res = AutomationState.toggleEnableDisable(this@ReplyXModeTileService)
                        mainHandler.post {
                            if (!res.ok && res.reason == "permissions_missing") {
                                dialogHolder[0]?.dismiss()
                                openRoute("/permissions")
                            } else {
                                render(res.snapshot)
                                syncTile(res.snapshot)
                            }
                        }
                    }
                }
            }
            headerRow.addView(toggleBtn)
            container.addView(headerRow)

            // Optional warning banner when permissions/config need attention
            if (snap.warningMessage != null) {
                val warnBox = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    background = pillDrawable(
                        fillColor = Color.parseColor("#2A2112"),
                        strokeColor = Color.parseColor("#6E4E1B"),
                        radiusDp = 10,
                    )
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    ).apply { topMargin = dp(12) }
                    setOnClickListener {
                        val targetRoute = snap.actionRoute ?: "/permissions"
                        dialogHolder[0]?.dismiss()
                        openRoute(targetRoute)
                    }
                }
                warnBox.addView(
                    TextView(this).apply {
                        text = "${snap.warningMessage} · Tap to fix"
                        setTextColor(Color.parseColor("#FFD68A"))
                        setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    }
                )
                container.addView(warnBox)
            }

            // Section label
            container.addView(
                TextView(this).apply {
                    text = "MODES (${snap.modes.size + 1})"
                    setTextColor(Color.parseColor("#7A808D"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                    setTypeface(Typeface.DEFAULT_BOLD)
                    setPadding(dp(2), dp(14), 0, dp(6))
                }
            )

            // Scrollable list of ALL available modes
            val listCol = LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
            }

            fun addModeRow(id: Long, title: String, subtitle: String, selected: Boolean) {
                val row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    background = pillDrawable(
                        fillColor = if (selected) Color.parseColor("#1D2230") else Color.parseColor("#111520"),
                        strokeColor = if (selected) Color.parseColor("#F0F1F4") else Color.parseColor("#1F2433"),
                        radiusDp = 12,
                    )
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                    ).apply { bottomMargin = dp(8) }
                    setOnClickListener {
                        AppExecutors.io.execute {
                            val res = AutomationState.selectMode(this@ReplyXModeTileService, id)
                            mainHandler.post {
                                if (!res.ok && res.reason == "permissions_missing") {
                                    dialogHolder[0]?.dismiss()
                                    openRoute("/permissions")
                                } else {
                                    render(res.snapshot)
                                    syncTile(res.snapshot)
                                }
                            }
                        }
                    }
                }

                val textCol = LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                }
                textCol.addView(
                    TextView(this).apply {
                        text = title
                        setTextColor(Color.parseColor("#F0F1F4"))
                        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                        setTypeface(if (selected) Typeface.DEFAULT_BOLD else Typeface.DEFAULT)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                    }
                )
                textCol.addView(
                    TextView(this).apply {
                        text = subtitle
                        setTextColor(Color.parseColor("#9096A4"))
                        setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                        setPadding(0, dp(2), 0, 0)
                    }
                )
                row.addView(textCol)

                row.addView(
                    TextView(this).apply {
                        text = if (selected) "✓ Active" else "Select"
                        setTextColor(if (selected) Color.parseColor("#F0F1F4") else Color.parseColor("#7A808D"))
                        setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                        setTypeface(if (selected) Typeface.DEFAULT_BOLD else Typeface.DEFAULT)
                        setPadding(dp(10), 0, 0, 0)
                    }
                )
                listCol.addView(row)
            }

            addModeRow(
                id = 0L,
                title = "Normal (Default)",
                subtitle = "Uses schedules and your default reply",
                selected = snap.activeModeId == 0L,
            )

            for (mode in snap.modes) {
                val modeSub = when {
                    !snap.corePermissionsGranted || !snap.smsReady -> "Requires phone & SMS permissions"
                    !mode.templateBody.isNullOrBlank() -> mode.templateBody
                    else -> "Uses default reply"
                }
                addModeRow(
                    id = mode.id,
                    title = mode.name,
                    subtitle = modeSub,
                    selected = snap.activeModeId == mode.id,
                )
            }

            val scroll = ScrollView(this).apply {
                addView(listCol)
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                )
            }
            container.addView(scroll)

            // Footer actions
            val footer = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.END
                setPadding(0, dp(6), 0, 0)
            }
            footer.addView(
                TextView(this).apply {
                    text = "Manage modes"
                    setTextColor(Color.parseColor("#A0A5B1"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                    setPadding(dp(10), dp(8), dp(14), dp(8))
                    setOnClickListener {
                        dialogHolder[0]?.dismiss()
                        openRoute("/modes")
                    }
                }
            )
            footer.addView(
                TextView(this).apply {
                    text = "Done"
                    setTextColor(Color.parseColor("#F0F1F4"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                    setTypeface(Typeface.DEFAULT_BOLD)
                    setPadding(dp(14), dp(8), dp(6), dp(8))
                    setOnClickListener { dialogHolder[0]?.dismiss() }
                }
            )
            container.addView(footer)
        }

        render(snapshot)

        val dialog = AlertDialog.Builder(this)
            .setView(container)
            .create()
        dialogHolder[0] = dialog
        showDialog(dialog)
    }

    private fun openRoute(route: String) {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_ROUTE, route)
        }
        @Suppress("DEPRECATION")
        startActivityAndCollapse(intent)
    }

    private fun syncTile(precomputed: AutomationState.Snapshot? = null) {
        val tile = qsTile ?: return
        val snap = precomputed ?: try {
            AutomationState.evaluate(this)
        } catch (_: Exception) {
            return
        }

        tile.state = when {
            !snap.corePermissionsGranted || !snap.smsReady -> Tile.STATE_INACTIVE
            snap.activeMode != null -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        tile.label = snap.activeMode?.name ?: "ReplyX Mode"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                !snap.corePermissionsGranted || !snap.smsReady -> "Setup needed"
                snap.activeMode != null -> "${snap.modes.size} modes · Active"
                snap.modes.isNotEmpty() -> "Normal · ${snap.modes.size} modes"
                else -> "Normal (tap)"
            }
        }
        tile.updateTile()
    }

    private fun pillDrawable(fillColor: Int, strokeColor: Int, radiusDp: Int = 18): GradientDrawable =
        GradientDrawable().apply {
            setColor(fillColor)
            setStroke(dp(1), strokeColor)
            cornerRadius = dp(radiusDp).toFloat()
        }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics,
        ).toInt()

    companion object {
        private const val TAG = "ReplyXModeTile"
    }
}
