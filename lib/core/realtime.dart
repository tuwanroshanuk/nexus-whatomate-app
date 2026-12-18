import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_client.dart';
import 'session.dart';

class RealtimeEvent {
  RealtimeEvent(this.type, this.payload);
  final String type;
  final Map<String, dynamic> payload;
}

class RealtimeService extends ChangeNotifier {
  RealtimeService(this.api, this.session);
  final WhatomateApi api;
  final SessionController session;

  final _events = StreamController<RealtimeEvent>.broadcast();
  Stream<RealtimeEvent> get events => _events.stream;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  bool _closing = false;
  bool connected = false;
  String? currentContactId;
  Map<String, dynamic>? _pendingPushRegistration;
  Completer<void>? _pushRegistrationAck;
  static const _nativePushChannel = MethodChannel(
    'uk.nexuscloud.whatomate/push',
  );

  Future<void>? _connecting;
  bool? serverPushEnabled;
  bool pushRegistered = false;

  Future<void> connect() {
    if (connected) return Future.value();
    return _connecting ??= _connect().whenComplete(() => _connecting = null);
  }

  Future<void> _connect() async {
    if (!session.authenticated || connected || _channel != null) return;
    _closing = false;
    try {
      final token = await session.websocketToken();
      if (_closing || !session.authenticated) return;
      if (token == null || token.isEmpty)
        throw StateError('No WebSocket token');
      final root = Uri.parse(api.serverRoot);
      final uri = root.replace(
        scheme: root.scheme == 'https' ? 'wss' : 'ws',
        path:
            '${root.path.endsWith('/') ? root.path.substring(0, root.path.length - 1) : root.path}/ws',
        query: null,
      );

      // Native sockets authenticate with a short-lived token. Android
      // doesn't have a browser Origin and the server accepts its absence.
      final channel = IOWebSocketChannel.connect(
        uri,
        connectTimeout: const Duration(seconds: 10),
      );
      _channel = channel;
      await channel.ready;
      if (_closing || _channel != channel) {
        await channel.sink.close();
        return;
      }
      channel.sink.add(
        jsonEncode({
          'type': 'auth',
          'payload': {'token': token},
        }),
      );
      _subscription = channel.stream.listen(
        _handle,
        onError: (_) => _lost(),
        onDone: _lost,
        cancelOnError: true,
      );
      connected = true;
      _attempt = 0;
      _startPing();
      notifyListeners();
      if (currentContactId != null) setCurrentContact(currentContactId);
      final registration = _pendingPushRegistration;
      if (registration != null && _pushRegistrationAck == null)
        _sendPushRegistration(registration);
    } catch (_) {
      _channel = null;
      connected = false;
      notifyListeners();
      _scheduleRetry();
    }
  }

  void _handle(dynamic raw) {
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final type = decoded['type']?.toString() ?? '';
      final rawPayload = decoded['payload'];
      final payload = rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : <String, dynamic>{'value': rawPayload};
      if (type == 'pong') return;
      if (type == 'push_registered' && _pendingPushRegistration != null) {
        pushRegistered = payload['registered'] == true;
        serverPushEnabled = payload['fcm_enabled'] as bool?;
        notifyListeners();
        final ack = _pushRegistrationAck;
        if (ack != null && !ack.isCompleted) ack.complete();
      }
      _events.add(RealtimeEvent(type, payload));
    } catch (_) {}
  }

  void setCurrentContact(String? contactId) {
    currentContactId = contactId;
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(
        _nativePushChannel
            .invokeMethod<void>('setCurrentContact', {'contactId': contactId})
            .catchError((_) {}),
      );
    }
    final channel = _channel;
    if (channel != null && connected) {
      channel.sink.add(
        jsonEncode({
          'type': 'set_contact',
          'payload': {'contact_id': contactId},
        }),
      );
    }
  }

  Future<void> registerPushToken(
    String token, {
    String platform = 'android',
    String deviceName = 'Android',
    String appVersion = '0.3.0',
  }) async {
    _pendingPushRegistration = {
      'token': token,
      'platform': platform,
      'device_name': deviceName,
      'app_version': appVersion,
    };
    final active = _pushRegistrationAck;
    if (active != null) {
      await active.future.timeout(const Duration(seconds: 8));
      return;
    }
    pushRegistered = false;
    final ack = Completer<void>();
    _pushRegistrationAck = ack;
    try {
      if (!connected) await connect();
      final pending = _pendingPushRegistration;
      if (!connected || pending == null || !session.authenticated) {
        throw StateError('Connect to the workspace and try again.');
      }
      _sendPushRegistration(pending);
      await ack.future.timeout(const Duration(seconds: 8));
      if (!pushRegistered)
        throw StateError('The server could not register this device.');
    } finally {
      if (identical(_pushRegistrationAck, ack)) _pushRegistrationAck = null;
    }
  }

  Future<String> testPush() async {
    if (!connected || !pushRegistered)
      return 'Reconnect and register this phone first.';
    final response = events.firstWhere(
      (event) => event.type == 'push_test_result',
    );
    _channel?.sink.add(jsonEncode({'type': 'test_push', 'payload': {}}));
    try {
      final event = await response.timeout(const Duration(seconds: 15));
      return event.payload['message']?.toString() ??
          'No response from the server.';
    } on TimeoutException {
      return 'No response. Check that the latest server is deployed.';
    }
  }

  void _sendPushRegistration(Map<String, dynamic> payload) {
    _channel?.sink.add(
      jsonEncode({'type': 'register_push_token', 'payload': payload}),
    );
  }

  Future<void> unregisterPushToken(String token) async {
    if (connected) {
      _channel?.sink.add(
        jsonEncode({
          'type': 'unregister_push_token',
          'payload': {'token': token},
        }),
      );
    }
    pushRegistered = false;
    serverPushEnabled = null;
    if (_pendingPushRegistration?['token'] == token)
      _pendingPushRegistration = null;
  }

  void _startPing() {
    _ping?.cancel();
    _ping = Timer.periodic(const Duration(seconds: 25), (_) {
      if (connected)
        _channel?.sink.add(jsonEncode({'type': 'ping', 'payload': {}}));
    });
  }

  void _lost() {
    _subscription?.cancel();
    _subscription = null;
    _ping?.cancel();
    _channel = null;
    final ack = _pushRegistrationAck;
    if (ack != null && !ack.isCompleted) {
      ack.completeError(
        StateError('Realtime connection lost during push registration'),
      );
    }
    _pushRegistrationAck = null;
    if (connected) {
      connected = false;
      notifyListeners();
    }
    if (!_closing) _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_closing || !session.authenticated || _retry?.isActive == true) return;
    final seconds = min(30, pow(2, min(_attempt, 5)).toInt());
    _attempt++;
    _retry = Timer(Duration(seconds: seconds), connect);
  }

  Future<void> disconnect() async {
    _closing = true;
    _pendingPushRegistration = null;
    pushRegistered = false;
    serverPushEnabled = null;
    _retry?.cancel();
    _ping?.cancel();
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
    connected = false;
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    _events.close();
    super.dispose();
  }
}
