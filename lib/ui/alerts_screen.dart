import 'dart:async';

import 'package:flutter/material.dart';

import '../core/push_bridge.dart';
import 'branding.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key, required this.push});
  final PushBridge push;
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with WidgetsBindingObserver {
  bool busy = false;
  String? result;
  PushBridge get push => widget.push;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(push.refreshChecks());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(push.refreshChecks());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> run(bool test) async {
    setState(() {
      busy = true;
      result = null;
    });
    try {
      if (test) {
        result = await push.realtime.testPush();
      } else {
        await push.initialize();
      }
    } catch (_) {
      result = 'Check your connection and retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget check(
    String title,
    bool? ok,
    String issue, {
    VoidCallback? fix,
    String? hint,
  }) => ListTile(
    leading: Icon(
      ok == true ? Icons.check_circle_outline : Icons.info_outline,
      color: ok == false ? rust : cobalt,
    ),
    title: Text(title),
    subtitle: Text(ok == true ? (hint ?? 'Enabled') : issue),
    trailing: fix == null ? null : const Icon(Icons.chevron_right),
    onTap: fix,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Calls and notifications')),
    body: AnimatedBuilder(
      animation: Listenable.merge([push, push.realtime]),
      builder: (context, _) {
        final checks = push.checks;
        final live = push.realtime;
        final registered = live.pushRegistered;
        final settings = push.session.user?['settings'];
        final alerts =
            settings is! Map || settings['new_message_alerts'] != false;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('This phone', style: display(32)),
            const SizedBox(height: 14),
            check(
              'Notifications',
              checks['notifications'],
              'Allow notifications in Android settings.',
              fix: () => push.openSettings('app'),
            ),
            check(
              'Incoming calls',
              checks['calls'],
              'Select an audible ringtone and enable pop-ups.',
              fix: () => push.openSettings('calls'),
            ),
            check(
              'Full-screen calls',
              checks['fullScreen'],
              'Allow full-screen alerts on the lock screen.',
              hint: 'Android may show a banner while unlocked.',
              fix: checks['fullScreen'] == false
                  ? push.openFullScreenIntentSettings
                  : null,
            ),
            check(
              'Microphone',
              checks['microphone'],
              'Allow microphone access to answer.',
              fix: () => push.openSettings('app'),
            ),
            check(
              'Messages',
              checks['messages'],
              'Enable message alerts and sound.',
              fix: () => push.openSettings('messages'),
            ),
            const SizedBox(height: 24),
            Text('Workspace', style: display(32)),
            const SizedBox(height: 14),
            check(
              'Live connection',
              live.connected,
              'Reconnecting…',
              hint: 'Connected',
            ),
            check(
              'Message alerts',
              alerts,
              'Turn on new message alerts in web settings.',
              hint: 'For incoming messages assigned to you.',
            ),
            check(
              'Phone registration',
              registered,
              push.lastError ?? 'Retry registration below.',
              hint: 'Registered on the server',
            ),
            check(
              'Server push',
              live.serverPushEnabled,
              live.serverPushEnabled == null
                  ? 'Update the server and retry registration.'
                  : 'Check the Firebase credentials in Dokploy.',
              hint: 'Configured. Send a test to verify delivery.',
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: busy || !registered || !live.connected
                  ? null
                  : () => run(true),
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Send test notification'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => run(false),
              child: const Text('Retry registration'),
            ),
            if (busy) const LinearProgressIndicator(),
            if (result != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(result!),
              ),
          ],
        );
      },
    ),
  );
}
