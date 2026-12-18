import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'realtime.dart';
import 'session.dart';

class NativeCallAction {
  const NativeCallAction({required this.action, required this.payload});
  final String action;
  final Map<String, dynamic> payload;
}

class PushBridge extends ChangeNotifier {
  PushBridge(this.session, this.realtime);

  final SessionController session;
  final RealtimeService realtime;

  static const _channel = MethodChannel('uk.nexuscloud.whatomate/push');
  static const _events = EventChannel('uk.nexuscloud.whatomate/push-events');

  static const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const applicationId = String.fromEnvironment('FIREBASE_APP_ID');
  static const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');

  final _callActions = StreamController<NativeCallAction>.broadcast();
  Stream<NativeCallAction> get callActions => _callActions.stream;
  Map<String, dynamic>? _pendingMessage;

  Map<String, dynamic>? takePendingMessage() {
    final value = _pendingMessage;
    _pendingMessage = null;
    return value;
  }

  StreamSubscription<dynamic>? _nativeEvents;
  bool configured = false;
  String? token;
  String? lastError;

  bool get supported => !kIsWeb && Platform.isAndroid;
  bool get hasFirebaseConfig =>
      projectId.isNotEmpty &&
      applicationId.isNotEmpty &&
      apiKey.isNotEmpty &&
      senderId.isNotEmpty;

  Map<String, dynamic> checks = {};
  Future<void>? _loading;
  StreamSubscription<RealtimeEvent>? _messages;

  Future<void> initialize() =>
      _loading ??= _initialize().whenComplete(() => _loading = null);

  Future<void> _initialize() async {
    if (!supported || !session.authenticated) return;
    _nativeEvents ??= _events.receiveBroadcastStream().listen(
      _handleNativeEvent,
    );
    _messages ??= realtime.events.listen((event) {
      if (event.type != 'new_message' || !session.authenticated) return;
      final msg = event.payload;
      if (shouldAlert(msg, session.userId, session.user?['settings'])) {
        unawaited(
          _channel
              .invokeMethod<void>('showMessage', {'payload': msg})
              .catchError((_) {}),
        );
      }
    });
    try {
      // Deliver a tap immediately, even during an FCM outage.
      final initial = await _channel.invokeMapMethod<String, dynamic>(
        'getInitialCallAction',
      );
      if (initial != null) _emitAction(initial);
      await refreshChecks();
      if (!hasFirebaseConfig) {
        lastError = 'This build has no Firebase configuration.';
        return;
      }
      final result = await _channel
          .invokeMapMethod<String, dynamic>('configure', {
            'projectId': projectId,
            'applicationId': applicationId,
            'apiKey': apiKey,
            'senderId': senderId,
          })
          .timeout(const Duration(seconds: 12));
      if (!session.authenticated) return;
      token = result?['token']?.toString();
      configured =
          result?['configured'] == true && (token?.isNotEmpty ?? false);
      if (!configured) throw StateError('Could not initialise Firebase.');
      await realtime.registerPushToken(token!);
      lastError = null;
    } catch (_) {
      lastError = configured
          ? 'Registration failed. Check the server connection and retry.'
          : 'Check Google Play services and the Firebase app configuration, then retry.';
    } finally {
      notifyListeners();
    }
  }

  static bool shouldAlert(
    Map<String, dynamic> msg,
    String? userId,
    dynamic settings,
  ) =>
      userId != null &&
      userId.isNotEmpty &&
      msg['direction'] == 'incoming' &&
      msg['assigned_user_id'] == userId &&
      (settings is! Map || settings['new_message_alerts'] != false);

  Future<void> refreshChecks() async {
    if (!supported) return;
    try {
      checks =
          await _channel.invokeMapMethod<String, dynamic>(
            'notificationStatus',
          ) ??
          {};
    } on PlatformException {
      checks = {};
    }
    notifyListeners();
  }

  Future<void> openSettings(String section) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('notificationSettings', {
        'section': section,
      });
    } on PlatformException {
      lastError = 'Open Android settings, then Apps and Codait One.';
      notifyListeners();
    }
  }

  Future<void> requestNotificationPermission() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } catch (_) {}
  }

  Future<void> showOngoingCall({
    required String caller,
    required String status,
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('showOngoingCall', {
        'caller': caller,
        'status': status,
      });
    } catch (_) {}
  }

  Future<void> cancelOngoingCall() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('cancelOngoingCall');
    } catch (_) {}
  }

  Future<void> reportOutgoingTelecomCall({
    required String caller,
    required String address,
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('reportOutgoingTelecomCall', {
        'caller': caller,
        'address': address,
      });
    } catch (_) {}
  }

  Future<void> telecomSetActive() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('telecomSetActive');
    } catch (_) {}
  }

  Future<void> telecomSetInactive() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('telecomSetInactive');
    } catch (_) {}
  }

  Future<void> telecomEndCall() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('telecomEndCall');
    } catch (_) {}
  }

  Future<void> backgroundAfterCallAction() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('backgroundAfterCallAction');
    } catch (_) {}
  }

  Future<void> refreshRegistration() async {
    final value = token;
    if (value == null || value.isEmpty || !session.authenticated) return;
    await realtime.registerPushToken(value);
  }

  Future<void> unregister() async {
    final value = token;
    _pendingMessage = null;
    if (supported) {
      try {
        await _channel.invokeMethod<void>('clearPushSession');
      } catch (_) {}
    }
    if (value == null || value.isEmpty) return;
    try {
      // Do not require SessionController.authenticated here. Logout clears
      // the Flutter session first, but the already-authenticated WebSocket is
      // deliberately kept alive long enough to remove this device token.
      // Without this, a signed-out phone could remain in team call rotation.
      await realtime.unregisterPushToken(value);
    } catch (_) {}
    token = null;
    configured = false;
    notifyListeners();
  }

  Future<bool> canUseFullScreenIntent() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openFullScreenIntentSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openFullScreenIntentSettings');
    } catch (_) {}
  }

  void _handleNativeEvent(dynamic raw) {
    if (raw is Map) _emitAction(Map<String, dynamic>.from(raw));
  }

  void _emitAction(Map<String, dynamic> raw) {
    final action = raw['action']?.toString();
    if (action == null || action.isEmpty) return;
    final rawPayload = raw['payload'];
    final payload = rawPayload is Map
        ? Map<String, dynamic>.from(rawPayload)
        : <String, dynamic>{};
    if (action == 'token_changed') {
      if (session.authenticated && _loading == null) unawaited(initialize());
      return;
    }
    if (action == 'open_message') {
      _pendingMessage = payload;
      notifyListeners();
      return;
    }
    _callActions.add(NativeCallAction(action: action, payload: payload));
  }

  @override
  void dispose() {
    _nativeEvents?.cancel();
    _messages?.cancel();
    _callActions.close();
    super.dispose();
  }
}
