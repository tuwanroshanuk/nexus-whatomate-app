package uk.nexuscloud.whatomate_app

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class WhatomateMessagingService : FirebaseMessagingService() {
    override fun onCreate() {
        FirebaseBootstrap.ensure(this)
        TelecomCallBridge.initialize(this)
        CallNotificationHelper.createCallChannel(this)
        MessageNotificationHelper.createChannel(this)
        super.onCreate()
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        FirebaseBootstrap.saveToken(this, token)
        MainActivity.tokenChanged()
    }

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        val event = message.data["event"].orEmpty()
        val payload = message.data["payload"] ?: "{}"

        if (!FirebaseBootstrap.signedIn(this)) return
        when (event) {
            "new_message" -> MessageNotificationHelper.showMessage(this, payload)
            "push_test" -> MessageNotificationHelper.showMessage(this, payload, test = true)
            "call_transfer_waiting" -> {
                val age = if (message.sentTime > 0) System.currentTimeMillis() - message.sentTime else 0L
                if (age < 45000L) CallNotificationHelper.showIncomingCall(this, payload, age.coerceAtLeast(0))
            }
            "call_transfer_connected", "call_transfer_completed", "call_transfer_abandoned",
            "call_transfer_no_answer", "call_transfer_reassigned", "call_ended" ->
                CallNotificationHelper.endMatching(this, payload, event)
        }
    }
}
