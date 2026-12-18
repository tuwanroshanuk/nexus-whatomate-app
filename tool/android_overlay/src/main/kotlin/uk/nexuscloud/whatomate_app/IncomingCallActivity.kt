package uk.nexuscloud.whatomate_app

import android.Manifest
import android.app.Activity
import android.os.Build
import android.view.WindowManager
import android.graphics.drawable.GradientDrawable
import java.lang.ref.WeakReference
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat

class IncomingCallActivity : Activity() {
    companion object {
        @Volatile private var current = WeakReference<IncomingCallActivity>(null)
        fun dismiss(id: String) {
            val activity = current.get() ?: return
            activity.runOnUiThread {
                val raw = activity.intent.getStringExtra(EXTRA_PAYLOAD) ?: return@runOnUiThread
                val json = org.json.JSONObject(raw)
                if (json.optString("id").ifBlank { json.optString("transfer_id") } == id) activity.finish()
            }
        }
        const val EXTRA_PAYLOAD = "payload"
        const val EXTRA_CALLER = "caller"
        const val EXTRA_ACTION = "direct_action"
        const val CALL_NOTIFICATION_ID = 9001
        private const val MICROPHONE_PERMISSION_REQUEST = 9002
    }

    private var pendingAnswer = false
    private var subtitleView: TextView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        current = WeakReference(this)
        handleIntent()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent()
    }

    private fun handleIntent() {
        val raw = intent.getStringExtra(EXTRA_PAYLOAD).orEmpty()
        if (!CallNotificationHelper.isCurrent(this, raw)) {
            finish()
            return
        }
        TelecomCallBridge.initialize(this)

        val directAction = intent.getStringExtra(EXTRA_ACTION)
        if (directAction == "answer") {
            answerWithPermission()
            return
        }
        if (directAction == "decline") {
            TelecomCallBridge.declineFromApp()
            launchFlutter("decline")
            return
        }

        showIncomingUi()
    }

    private fun showIncomingUi() {
        val caller = intent.getStringExtra(EXTRA_CALLER).orEmpty().ifBlank { "Incoming call" }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 72, 48, 72)
            setBackgroundColor(Color.rgb(7, 56, 249))
            layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        val title = TextView(this).apply {
            text = caller
            textSize = 44f
            maxLines = 3
            ellipsize = android.text.TextUtils.TruncateAt.END
            typeface = androidx.core.content.res.ResourcesCompat.getFont(context, R.font.oswald)
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        val subtitle = TextView(this).apply {
            text = "Codait One   /   Incoming voice call"
            textSize = 16f
            setTextColor(Color.rgb(217, 233, 255))
            gravity = Gravity.CENTER
            setPadding(0, 18, 0, 64)
        }
        subtitleView = subtitle
        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        fun Button.style(fill: Int, ink: Int) {
            background = GradientDrawable().apply { cornerRadius = 160f; setColor(fill) }
            setTextColor(ink)
            isAllCaps = false
            textSize = 17f
            minHeight = (58 * resources.displayMetrics.density).toInt()
        }
        val decline = Button(this).apply {
            style(Color.rgb(138, 43, 18), Color.WHITE)
            text = "Decline"
            setOnClickListener {
                TelecomCallBridge.declineFromApp()
                launchFlutter("decline")
            }
        }
        val answer = Button(this).apply {
            style(Color.rgb(255, 231, 155), Color.rgb(11, 18, 57))
            text = "Answer"
            setOnClickListener { answerWithPermission() }
        }
        actions.addView(decline, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginEnd = 16 })
        actions.addView(answer, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = 16 })
        val logo = android.widget.ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher_foreground)
            setColorFilter(Color.rgb(255, 248, 235))
        }
        val side = (112 * resources.displayMetrics.density).toInt()
        root.addView(logo, LinearLayout.LayoutParams(side, side))
        root.addView(title, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(subtitle, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        root.addView(actions, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        setContentView(android.widget.ScrollView(this).apply { isFillViewport = true; addView(root) })
    }

    private fun answerWithPermission() {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            TelecomCallBridge.answerFromApp()
            launchFlutter("answer")
            return
        }

        pendingAnswer = true
        if (subtitleView == null) showIncomingUi()
        subtitleView?.text = "Microphone permission is required to answer"
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            MICROPHONE_PERMISSION_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MICROPHONE_PERMISSION_REQUEST || !pendingAnswer) return
        pendingAnswer = false
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            TelecomCallBridge.answerFromApp()
            launchFlutter("answer")
        } else {
            subtitleView?.text = "Microphone permission denied — enable it to answer calls"
        }
    }

    private fun launchFlutter(action: String) {
        val payload = intent.getStringExtra(EXTRA_PAYLOAD) ?: "{}"
        if (!CallNotificationHelper.isCurrent(this, payload)) {
            finish()
            return
        }
        CallNotificationHelper.cancelIncomingCall(this, answered = action == "answer", remember = action != "decline")
        startActivity(Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(MainActivity.EXTRA_CALL_ACTION, action)
            putExtra(MainActivity.EXTRA_CALL_PAYLOAD, payload)
        })
        finish()
    }
}
