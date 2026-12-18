package uk.nexuscloud.whatomate_app

import android.app.Notification
import android.os.Handler
import android.os.Looper
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import org.json.JSONObject

object CallNotificationHelper {
    const val CALL_CHANNEL_ID = "whatomate_calls"
    private const val CALL_CHANNEL_NAME = "Codait One calls"
    private const val ACTIVE_CALL_CHANNEL_ID = "whatomate_active_calls"
    private const val ACTIVE_CALL_CHANNEL_NAME = "Active Codait One calls"
    private const val ACTIVE_CALL_NOTIFICATION_ID = 9003

    private val handler = Handler(Looper.getMainLooper())
    private var currentId: String? = null
    private var currentCall: String? = null
    private var timeout: Runnable? = null
    private const val PREFS = "codait_ringing"

    private fun idOf(json: JSONObject) = json.optString("id").ifBlank { json.optString("transfer_id") }

    @Synchronized
    fun isCurrent(context: Context, payload: String): Boolean {
        val json = runCatching { JSONObject(payload) }.getOrNull() ?: return false
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val id = idOf(json)
        return id.isNotBlank() && id == prefs.getString("id", null) &&
            prefs.getLong("until", 0L) > System.currentTimeMillis()
    }

    @Synchronized
    fun showIncomingCall(context: Context, payload: String, ageMs: Long = 0) {
        val json = runCatching { JSONObject(payload) }.getOrNull() ?: return
        val id = idOf(json)
        if (id.isBlank() || ageMs >= 45000L) return
        if (!androidx.core.app.NotificationManagerCompat.from(context).areNotificationsEnabled()) return
        createCallChannel(context)
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        if (isCurrent(context, payload) || prefs.getLong("closed.$id", 0) > now) return
        if (prefs.getLong("until", 0) > now) return
        val duration = 45000L - ageMs
        currentId = id
        currentCall = json.optString("whatsapp_call_id")
        prefs.edit().putString("id", id).putString("call",currentCall).putLong("until",now + duration).apply()
        val app = context.applicationContext
        timeout?.let { handler.removeCallbacks(it) }
        timeout = Runnable { cancelIncomingCall(app, id) }.also { handler.postDelayed(it, duration) }
        TelecomCallBridge.reportIncoming(app, payload)
        val caller = sequenceOf(
            json.optString("contact_name"),
            json.optString("caller_name"),
            json.optString("caller_phone"),
        ).firstOrNull { it.isNotBlank() } ?: "Incoming call"

        val fullScreen = callActivityIntent(context, payload, caller, null, 9100)
        val answer = callActivityIntent(context, payload, caller, "answer", 9101)
        val decline = callActivityIntent(context, payload, caller, "decline", 9102)
        val person = Person.Builder().setName(caller).setImportant(true).build()

        val notification = NotificationCompat.Builder(context, CALL_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setContentTitle(caller)
            .setContentText("Incoming Codait One call")
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setTimeoutAfter(duration)
            .setColor(0xff0738f9.toInt())
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setVibrate(longArrayOf(0, 450, 250, 450))
            .apply {
                if (Build.VERSION.SDK_INT < 34 || context.getSystemService(NotificationManager::class.java)!!.canUseFullScreenIntent()) {
                    setFullScreenIntent(fullScreen, true)
                }
            }
            .setContentIntent(fullScreen)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(person, decline, answer))
            .addPerson(person)
            .build()

        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        context.getSystemService(NotificationManager::class.java)!!
            .notify(IncomingCallActivity.CALL_NOTIFICATION_ID, notification)
    }

    fun showOngoingCall(context: Context, caller: String, status: String) {
        createActiveCallChannel(context)
        // Once a call is connected/being placed, the ringing notification is
        // no longer authoritative. Replace it with the persistent active-call
        // notification so Home/lock-screen users retain a way back and a
        // direct Hang Up action.
        cancelIncomingCall(context, answered = true)

        val displayName = caller.ifBlank { "Codait One call" }
        val open = mainActivityIntent(context, null, 9200)
        val hangup = mainActivityIntent(context, "hangup", 9201)
        val person = Person.Builder().setName(displayName).setImportant(true).build()
        val text = status.ifBlank { "Call in progress" }

        val builder = NotificationCompat.Builder(context, ACTIVE_CALL_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.sym_call_outgoing)
            .setContentTitle(displayName)
            .setContentText(text)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(open)
            .addPerson(person)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setStyle(NotificationCompat.CallStyle.forOngoingCall(person, hangup))
        } else {
            builder.addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Hang up",
                hangup,
            )
        }

        context.getSystemService(NotificationManager::class.java)!!
            .notify(ACTIVE_CALL_NOTIFICATION_ID, builder.build())
    }

    @Synchronized
    fun endMatching(context: Context, raw: String, event: String) {
        val json = runCatching { JSONObject(raw) }.getOrNull() ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val id = if (event == "call_ended") {
            val call = json.optString("call_id")
            if (call.isBlank() || call != (currentCall ?: prefs.getString("call", null))) return
            currentId ?: prefs.getString("id", null) ?: return
        } else idOf(json)
        if (id.isBlank()) return
        // A reassignment can legitimately offer the same transfer again.
        cancelIncomingCall(context, id, remember = event != "call_transfer_reassigned")
    }

    @Synchronized
    fun cancelIncomingCall(context: Context, id: String? = null, answered: Boolean = false, remember: Boolean = true) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val active = currentId ?: prefs.getString("id", null)
        val target = id ?: active
        if (target != null && remember) {
            val now = System.currentTimeMillis()
            val edit = prefs.edit()
            prefs.all.forEach { (key, value) ->
                if (key.startsWith("closed.") && value is Long && value < now) edit.remove(key)
            }
            edit.putLong("closed.$target",now + 60000L).apply()
        }
        if (active == null || active != target) return
        timeout?.let { handler.removeCallbacks(it) }
        timeout = null
        currentId = null
        currentCall = null
        prefs.edit().remove("id").remove("call").remove("until").apply()
        IncomingCallActivity.dismiss(active)
        if (!answered) TelecomCallBridge.endFromServer()
        context.getSystemService(NotificationManager::class.java)!!
            .cancel(IncomingCallActivity.CALL_NOTIFICATION_ID)
    }

    fun cancelOngoingCall(context: Context) {
        context.getSystemService(NotificationManager::class.java)!!
            .cancel(ACTIVE_CALL_NOTIFICATION_ID)
    }

    fun createCallChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)!!
        if (manager.getNotificationChannel(CALL_CHANNEL_ID) != null) return
        val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val channel = NotificationChannel(
            CALL_CHANNEL_ID,
            CALL_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Incoming Codait One voice calls"
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 450, 250, 450)
            setSound(sound, audioAttributes)
            lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    private fun createActiveCallChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)!!
        if (manager.getNotificationChannel(ACTIVE_CALL_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            ACTIVE_CALL_CHANNEL_ID,
            ACTIVE_CALL_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Ongoing Codait One voice calls"
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    private fun mainActivityIntent(
        context: Context,
        directAction: String?,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (directAction != null) {
                putExtra(MainActivity.EXTRA_CALL_ACTION, directAction)
                putExtra(MainActivity.EXTRA_CALL_PAYLOAD, "{}")
            }
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun callActivityIntent(
        context: Context,
        payload: String,
        caller: String,
        directAction: String?,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, IncomingCallActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            action = "uk.nexuscloud.whatomate_app.ring." + idOf(JSONObject(payload)) + "." + requestCode
            putExtra(IncomingCallActivity.EXTRA_PAYLOAD, payload)
            putExtra(IncomingCallActivity.EXTRA_CALLER, caller)
            if (directAction != null) putExtra(IncomingCallActivity.EXTRA_ACTION, directAction)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
