import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whatomate_app/core/api_client.dart';
import 'package:whatomate_app/core/push_bridge.dart';
import 'package:whatomate_app/core/realtime.dart';
import 'package:whatomate_app/core/session.dart';
import 'package:whatomate_app/ui/branding.dart';
import 'package:whatomate_app/ui/root.dart';

class FakeApi implements WhatomateApi {
  FakeApi([this.serverRoot = 'https://one.codait.uk']);
  @override
  final String serverRoot;
  @override
  Future<String?> get savedServer async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestSession extends SessionController {
  TestSession(super.api);
  @override
  Future<String?> websocketToken() async => 'test';
}

void main() {
  test('only assigned incoming messages with alerts enabled notify', () {
    const data = {'direction': 'incoming', 'assigned_user_id': 'one'};
    expect(PushBridge.shouldAlert(data, 'one', {}), isTrue);
    expect(PushBridge.shouldAlert(data, 'two', {}), isFalse);
    expect(
      PushBridge.shouldAlert(data, 'one', {'new_message_alerts': false}),
      isFalse,
    );
    expect(
      PushBridge.shouldAlert({...data, 'direction': 'outgoing'}, 'one', {}),
      isFalse,
    );
    expect(
      PushBridge.shouldAlert({'direction': 'incoming'}, null, {}),
      isFalse,
    );
  });

  test(
    'simultaneous sign-in and push start use one socket, then accept a server test',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final api = FakeApi('http://127.0.0.1:${server.port}');
      final session = TestSession(api)..user = {'id': 'one'};
      final service = RealtimeService(api, session);
      var sockets = 0;
      final received = <String>[];
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets++;
        socket.listen((raw) {
          final type = jsonDecode(raw as String)['type'] as String;
          received.add(type);
          if (type == 'register_push_token')
            socket.add(
              '{"type":"push_registered","payload":{"registered":true,"fcm_enabled":false}}',
            );
          if (type == 'test_push')
            socket.add(
              '{"type":"push_test_result","payload":{"message":"Firebase disabled"}}',
            );
        });
      });
      await Future.wait([
        service.connect(),
        service.connect(),
        service.registerPushToken('test-device'),
      ]);
      expect(sockets, 1);
      expect(received, ['auth', 'register_push_token']);
      expect(service.pushRegistered, isTrue);
      expect(service.serverPushEnabled, isFalse);
      expect(await service.testPush(), 'Firebase disabled');
      await service.unregisterPushToken('test-device');
      await service.disconnect();
      expect(service.pushRegistered, isFalse);
    },
  );

  testWidgets(
    'small phone login exposes the workspace address and password visibility',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: LoginScreen(session: TestSession(FakeApi())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('one.codait.uk'), findsOneWidget);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide password'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
