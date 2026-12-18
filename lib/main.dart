import 'dart:async';

import 'package:flutter/material.dart';

import 'core/api_client.dart';
import 'core/calling.dart';
import 'core/desktop_call_bridge.dart';
import 'core/push_bridge.dart';
import 'core/realtime.dart';
import 'core/session.dart';
import 'ui/root.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDesktopWindow();
  final api = await WhatomateApi.create();
  final session = SessionController(api);
  await session.bootstrap();
  final realtime = RealtimeService(api, session);
  final calls = CallingService(api, realtime);
  final desktopCalls = DesktopCallBridge(calls);
  await desktopCalls.initialize();
  final push = PushBridge(session, realtime);
  final coordinator = NativeCallCoordinator(api, session, calls, push);
  await coordinator.start();

  String? activeAccount;
  Future<void> runtime = Future.value();
  void updateRuntime() {
    final account = session.authenticated
        ? '${session.organizationId}/${session.userId}'
        : null;
    if (account == activeAccount) return;
    final previous = activeAccount;
    activeAccount = account;
    runtime = runtime.then((_) async {
      if (previous != null) {
        await push.unregister();
        await realtime.disconnect();
      }
      if (account == null || account != activeAccount) return;
      // Do not block the first frame or a cold-start Answer on network I/O.
      unawaited(realtime.connect());
      unawaited(push.requestNotificationPermission());
      await push.initialize();
    });
  }

  session.addListener(updateRuntime);

  // Mirror the WebRTC call into Android's persistent notification and Telecom
  // lifecycle. Telecom is used for OS-level call coordination/audio routing;
  // the Whatomate backend remains authoritative for signaling and media.
  String nativeCallSignature = '';
  String telecomCallIdentity = '';
  String telecomStatus = '';
  bool telecomOnHold = false;

  void syncNativeCallSurfaces() {
    final state = calls.state;
    if (!state.active) {
      if (nativeCallSignature.isNotEmpty) {
        nativeCallSignature = '';
        unawaited(push.cancelOngoingCall());
      }
      if (telecomCallIdentity.isNotEmpty) {
        telecomCallIdentity = '';
        telecomStatus = '';
        telecomOnHold = false;
        unawaited(push.telecomEndCall());
      }
      return;
    }

    final caller = state.contactName.trim().isNotEmpty
        ? state.contactName.trim()
        : (state.phone.trim().isNotEmpty
              ? state.phone.trim()
              : 'Codait One call');
    final status = state.status.replaceAll('_', ' ');
    final signature = '$caller|$status';
    if (signature != nativeCallSignature) {
      nativeCallSignature = signature;
      unawaited(push.showOngoingCall(caller: caller, status: status));
    }

    final identity =
        state.callLogId ?? state.transferId ?? '${state.direction}:$caller';
    if (telecomCallIdentity.isEmpty) {
      telecomCallIdentity = identity;
      telecomStatus = state.status;
      telecomOnHold = state.onHold;
      // Incoming calls are registered by the FCM/realtime native call path
      // before the user answers. Outgoing calls originate in Flutter, so they
      // must be introduced to Telecom here.
      if (state.direction == 'outgoing') {
        unawaited(
          push.reportOutgoingTelecomCall(caller: caller, address: state.phone),
        );
      }
    }

    if (state.status == 'answered' && telecomStatus != 'answered') {
      unawaited(push.telecomSetActive());
    }
    if (state.onHold != telecomOnHold) {
      if (state.onHold) {
        unawaited(push.telecomSetInactive());
      } else {
        unawaited(push.telecomSetActive());
      }
      telecomOnHold = state.onHold;
    }
    telecomStatus = state.status;
  }

  calls.addListener(syncNativeCallSurfaces);
  syncNativeCallSurfaces();

  runApp(
    WhatomateRoot(
      api: api,
      session: session,
      realtime: realtime,
      calls: calls,
      push: push,
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => updateRuntime());
}

class NativeCallCoordinator {
  NativeCallCoordinator(this.api, this.session, this.calls, this.push);

  final WhatomateApi api;
  final SessionController session;
  final CallingService calls;
  final PushBridge push;
  StreamSubscription<NativeCallAction>? _subscription;
  bool _handling = false;

  Future<void> start() async {
    _subscription ??= push.callActions.listen((action) {
      unawaited(_handle(action));
    });
  }

  Future<void> _handle(NativeCallAction action) async {
    if (_handling || !session.authenticated) return;
    _handling = true;
    try {
      if (action.action == 'hangup') {
        if (calls.state.active) await calls.hangup();
        return;
      }
      if (action.action == 'hold') {
        if (calls.state.active && !calls.state.onHold) await calls.hold();
        return;
      }
      if (action.action == 'resume') {
        if (calls.state.active && calls.state.onHold) await calls.resume();
        return;
      }

      if (action.action != 'answer' && action.action != 'decline') return;
      final transfer = await _resolveTransfer(action.payload);
      if (transfer == null) {
        if (!calls.state.active) await push.telecomEndCall();
        return;
      }
      final transferId = transfer['id']?.toString();
      if (transferId == null || transferId.isEmpty) return;

      if (action.action == 'answer') {
        await calls.acceptTransfer(transfer);
      } else if (action.action == 'decline') {
        // Decline is now an authoritative routing decision: the server records
        // this agent as tried and immediately advances the same IVR/team
        // transfer to another eligible agent without ending the caller leg.
        await calls.declineTransfer(transfer);
      }
    } catch (_) {
      if (!calls.state.active) await push.telecomEndCall();
      // A stale native notification may race with another web/mobile surface
      // accepting the call. The server owns the authoritative transfer state,
      // so this device never retries a failed claim blindly.
    } finally {
      if (action.action == 'decline') {
        await push.backgroundAfterCallAction();
      }
      _handling = false;
    }
  }

  Future<Map<String, dynamic>?> _resolveTransfer(
    Map<String, dynamic> payload,
  ) async {
    final id = (payload['id'] ?? payload['transfer_id'])?.toString();
    if (id == null || !RegExp(r'^[a-fA-F0-9-]{36}$').hasMatch(id)) return null;
    // A stale action must never answer or decline another waiting caller.
    final data = api.unwrap(await api.get('/call-transfers/$id'));
    if (data is! Map || data['id'] != id || data['status'] != 'waiting')
      return null;
    if (data['agent_id'] != null && data['agent_id'] != session.userId)
      return null;
    return Map<String, dynamic>.from(data);
  }
}
