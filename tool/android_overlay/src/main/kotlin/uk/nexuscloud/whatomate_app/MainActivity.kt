package uk.nexuscloud.whatomate_app

import android.Manifest
import java.lang.ref.WeakReference
import androidx.core.app.NotificationManagerCompat
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : FlutterActivity(), EventChannel.StreamHandler {
    companion object {
        private var activeInstance = WeakReference<MainActivity>(null)

        fun tokenChanged() {
            activeInstance.get()?.let { owner -> owner.runOnUiThread {
                owner.eventSink?.success(mapOf("action" to "token_changed"))
            } }
        }

        const val EXTRA_CALL_ACTION = "whatomate_call_action"
        const val EXTRA_CALL_PAYLOAD = "whatomate_call_payload"
        private const val METHOD_CHANNEL = "uk.nexuscloud.whatomate/push"
        private const val EVENT_CHANNEL = "uk.nexuscloud.whatomate/push-events"
        private const val NOTIFICATION_PERMISSION_REQUEST = 9041
    }

    private var eventSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeInstance = WeakReference(this)
        TelecomCallBridge.initialize(this)
        CallNotificationHelper.createCallChannel(this)
        MessageNotificationHelper.createChannel(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "configure" -> {
                        val projectId = call.argument<String>("projectId").orEmpty()
                        val applicationId = call.argument<String>("applicationId").orEmpty()
                        val apiKey = call.argument<String>("apiKey").orEmpty()
                        val senderId = call.argument<String>("senderId").orEmpty()
                        if (projectId.isBlank() || applicationId.isBlank() || apiKey.isBlank() || senderId.isBlank()) {
                            result.error("firebase_config", "Firebase configuration is incomplete", null)
                            return@setMethodCallHandler
                        }
                        FirebaseBootstrap.setSignedIn(this, true)
                        val app = FirebaseBootstrap.configure(this, projectId, applicationId, apiKey, senderId)
                        if (app == null) {
                            result.error("firebase_init", "Firebase could not be initialized", null)
                            return@setMethodCallHandler
                        }
                        FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                            if (!task.isSuccessful) {
                                result.error("fcm_token", task.exception?.message ?: "Unable to get FCM token", null)
                                return@addOnCompleteListener
                            }
                            val token = task.result
                            FirebaseBootstrap.saveToken(this, token)
                            result.success(mapOf("configured" to true, "token" to token))
                        }
                    }
                    "notificationStatus" -> result.success(notificationStatus())
                    "notificationSettings" -> {
                        val section = call.argument<String>("section")
                        val channel = when(section) {
                            "calls" -> CallNotificationHelper.CALL_CHANNEL_ID
                            "messages" -> MessageNotificationHelper.CHANNEL_ID
                            else -> null
                        }
                        val settings = if (Build.VERSION.SDK_INT >= 26 && channel != null) {
                            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                .putExtra(Settings.EXTRA_CHANNEL_ID, channel)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                        }
                        startActivity(settings)
                        result.success(null)
                    }
                    "clearPushSession" -> {
                        FirebaseBootstrap.setSignedIn(this, false)
                        CallNotificationHelper.cancelIncomingCall(this)
                        NotificationManagerCompat.from(this).cancelAll()
                        MessageNotificationHelper.setActiveContact(null)
                        result.success(null)
                    }
                    "showMessage" -> {
                        val payload = call.argument<Map<String, Any?>>("payload") ?: emptyMap()
                        MessageNotificationHelper.showMessage(this, JSONObject(payload).toString())
                        result.success(null)
                    }
                    "showIncomingCall" -> {
                        val payload = call.argument<Map<String, Any?>>("payload") ?: emptyMap()
                        val encoded = JSONObject(payload).toString()
                        CallNotificationHelper.showIncomingCall(this, encoded)
                        result.success(null)
                    }
                    "cancelIncomingCall" -> {
                        CallNotificationHelper.cancelIncomingCall(this, call.argument<String>("id"),
                            call.argument<Boolean>("answered") == true)
                        result.success(null)
                    }
                    "showOngoingCall" -> {
                        val caller = call.argument<String>("caller").orEmpty()
                        val status = call.argument<String>("status").orEmpty()
                        CallNotificationHelper.showOngoingCall(this, caller, status)
                        result.success(null)
                    }
                    "cancelOngoingCall" -> {
                        CallNotificationHelper.cancelOngoingCall(this)
                        result.success(null)
                    }
                    "reportOutgoingTelecomCall" -> {
                        TelecomCallBridge.reportOutgoing(
                            this,
                            call.argument<String>("caller").orEmpty(),
                            call.argument<String>("address").orEmpty(),
                        )
                        result.success(null)
                    }
                    "telecomSetActive" -> {
                        TelecomCallBridge.setActiveFromApp()
                        result.success(null)
                    }
                    "telecomSetInactive" -> {
                        TelecomCallBridge.setInactiveFromApp()
                        result.success(null)
                    }
                    "telecomEndCall" -> {
                        TelecomCallBridge.endFromApp()
                        result.success(null)
                    }
                    "backgroundAfterCallAction" -> {
                        // Decline may cold-start MainActivity so Flutter can make
                        // the authenticated server request. Once routing is
                        // complete, return the task to the background instead of
                        // stranding the user on the app's Calls tab.
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    "getInitialCallAction" -> result.success(consumeCallAction(intent))
                    "requestNotificationPermission" -> {
                        requestNotificationPermission()
                        result.success(null)
                    }
                    "setCurrentContact" -> {
                        MessageNotificationHelper.setActiveContact(
                            call.argument<String>("contactId"),
                        )
                        result.success(null)
                    }
                    "canUseFullScreenIntent" -> {
                        val manager = getSystemService(NotificationManager::class.java)!!
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            manager.canUseFullScreenIntent()
                        } else true
                        result.success(allowed)
                    }
                    "openFullScreenIntentSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                                data = Uri.parse("package:$packageName")
                            })
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (eventSink != null) consumeCallAction(intent)?.let { eventSink?.success(it) }
    }

    override fun onResume() {
        super.onResume()
        MessageNotificationHelper.setAppForeground(true)
        if (eventSink != null) consumeCallAction(intent)?.let { eventSink?.success(it) }
    }

    override fun onPause() {
        MessageNotificationHelper.setAppForeground(false)
        super.onPause()
    }

    override fun onDestroy() {
        // Home/lock-screen do not finish the Activity, so calls continue in the
        // background. If the user actually finishes the task/activity, ask
        // Flutter to terminate any active call before the engine is detached.
        // If Android kills the process too abruptly for this callback, the Go
        // server's agent PeerConnection disconnect handler ends the call leg.
        if (isFinishing) {
            eventSink?.success(mapOf("action" to "hangup", "payload" to emptyMap<String, Any?>()))
        }
        super.onDestroy()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        if (events != null) consumeCallAction(intent)?.let { events.success(it) }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun consumeCallAction(source: Intent?): Map<String, Any?>? {
        source ?: return null
        val action = source.getStringExtra(EXTRA_CALL_ACTION) ?: return null
        val rawPayload = source.getStringExtra(EXTRA_CALL_PAYLOAD) ?: "{}"
        source.removeExtra(EXTRA_CALL_ACTION)
        source.removeExtra(EXTRA_CALL_PAYLOAD)
        val parsed = mutableMapOf<String, Any?>()
        try {
            val json = JSONObject(rawPayload)
            for (key in json.keys()) parsed[key] = standardJsonValue(json.opt(key))
        } catch (_: Exception) {
            parsed["raw"] = rawPayload
        }
        return mapOf("action" to action, "payload" to parsed)
    }

    private fun standardJsonValue(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> mutableMapOf<String, Any?>().apply {
            for (key in value.keys()) this[key] = standardJsonValue(value.opt(key))
        }
        is JSONArray -> List(value.length()) { index -> standardJsonValue(value.opt(index)) }
        else -> value
    }

    private fun notificationStatus(): Map<String, Boolean> {
        val manager = getSystemService(NotificationManager::class.java)!!
        val notifications = NotificationManagerCompat.from(this).areNotificationsEnabled()
        val calls = if (Build.VERSION.SDK_INT >= 26) manager.getNotificationChannel(CallNotificationHelper.CALL_CHANNEL_ID) else null
        val messages = if (Build.VERSION.SDK_INT >= 26) manager.getNotificationChannel(MessageNotificationHelper.CHANNEL_ID) else null
        return mapOf(
            "notifications" to notifications,
            "calls" to (notifications && (calls == null || (calls.importance >= 4 && calls.sound != null))),
            "messages" to (notifications && (messages == null || messages.importance >= 3)),
            "fullScreen" to (Build.VERSION.SDK_INT < 34 || manager.canUseFullScreenIntent()),
            "microphone" to (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
        )
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST,
            )
        }
    }
}
