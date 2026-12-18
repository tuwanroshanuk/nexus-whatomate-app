import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/data_repository.dart';
import '../core/session.dart';
import 'branding.dart';
import 'dashboard_screen.dart';
import 'management_catalog.dart';

class ToolsHubScreen extends StatefulWidget {
  const ToolsHubScreen({
    super.key,
    required this.repo,
    required this.session,
    required this.api,
    required this.openChats,
    required this.openAlerts,
    required this.openContacts,
    required this.openDialer,
    required this.openCalls,
  });

  final DataRepository repo;
  final SessionController session;
  final WhatomateApi api;
  final VoidCallback? openAlerts;
  final VoidCallback openChats;
  final VoidCallback openContacts;
  final VoidCallback openDialer;
  final VoidCallback openCalls;

  @override
  State<ToolsHubScreen> createState() => _ToolsHubScreenState();
}

class _ToolsHubScreenState extends State<ToolsHubScreen> {
  String selectedGroup = 'Overview';

  static const groups = [
    'Overview',
    'Messaging',
    'Automation',
    'Calling',
    'Insights',
    'Manage',
    'System',
  ];
  static const modules = <_ToolDef>[
    _ToolDef(
      'Dashboard',
      '/analytics/dashboard',
      [],
      Icons.dashboard_outlined,
      'analytics',
      group: 'Overview',
      single: true,
    ),
    _ToolDef(
      'Campaigns',
      '/campaigns',
      ['campaigns'],
      Icons.campaign_outlined,
      'campaigns',
      group: 'Messaging',
    ),
    _ToolDef(
      'Templates',
      '/templates',
      ['templates'],
      Icons.description_outlined,
      'templates',
      group: 'Messaging',
    ),
    _ToolDef(
      'WhatsApp Flows',
      '/flows',
      ['flows'],
      Icons.account_tree_outlined,
      'flows.whatsapp',
      group: 'Messaging',
    ),
    _ToolDef(
      'Canned Responses',
      '/canned-responses',
      ['canned_responses'],
      Icons.quickreply_outlined,
      'canned_responses',
      group: 'Messaging',
    ),
    _ToolDef(
      'Chatbot',
      '/chatbot/settings',
      [],
      Icons.smart_toy_outlined,
      'settings.chatbot',
      group: 'Automation',
      single: true,
    ),
    _ToolDef(
      'Keywords',
      '/chatbot/keywords',
      ['keywords', 'rules'],
      Icons.key_outlined,
      'chatbot.keywords',
      group: 'Automation',
    ),
    _ToolDef(
      'Chatbot Flows',
      '/chatbot/flows',
      ['flows'],
      Icons.schema_outlined,
      'flows.chatbot',
      group: 'Automation',
    ),
    _ToolDef(
      'AI Contexts',
      '/chatbot/ai-contexts',
      ['ai_contexts', 'contexts'],
      Icons.psychology_outlined,
      'chatbot.ai',
      group: 'Automation',
    ),
    _ToolDef(
      'Agent Transfers',
      '/chatbot/transfers',
      ['transfers'],
      Icons.swap_horiz,
      'transfers',
      group: 'Automation',
    ),
    _ToolDef(
      'IVR Flows',
      '/ivr-flows',
      ['ivr_flows'],
      Icons.call_split_outlined,
      'ivr_flows',
      group: 'Calling',
    ),
    _ToolDef(
      'Call Transfers',
      '/call-transfers',
      ['call_transfers'],
      Icons.phone_forwarded_outlined,
      'call_transfers',
      group: 'Calling',
    ),
    _ToolDef(
      'Agent Analytics',
      '/analytics/agents',
      ['agents', 'analytics'],
      Icons.analytics_outlined,
      'analytics.agents',
      group: 'Insights',
    ),
    _ToolDef(
      'Meta Insights',
      '/analytics/meta',
      [],
      Icons.insights_outlined,
      'analytics',
      group: 'Insights',
      single: true,
    ),
    _ToolDef(
      'Accounts',
      '/accounts',
      ['accounts'],
      Icons.business_outlined,
      'accounts',
      group: 'Manage',
    ),
    _ToolDef(
      'Contacts',
      '/contacts',
      ['contacts'],
      Icons.contacts_outlined,
      'contacts',
      group: 'Manage',
    ),
    _ToolDef(
      'Catalogs',
      '/catalogs',
      ['catalogs'],
      Icons.storefront_outlined,
      'catalogs',
      group: 'Manage',
    ),
    _ToolDef(
      'Tags',
      '/tags',
      ['tags'],
      Icons.sell_outlined,
      'tags',
      group: 'Manage',
    ),
    _ToolDef(
      'Teams',
      '/teams',
      ['teams'],
      Icons.groups_outlined,
      'teams',
      group: 'Manage',
    ),
    _ToolDef(
      'Users',
      '/users',
      ['users'],
      Icons.people_outline,
      'users',
      group: 'Manage',
    ),
    _ToolDef(
      'Roles',
      '/roles',
      ['roles'],
      Icons.admin_panel_settings_outlined,
      'roles',
      group: 'Manage',
    ),
    _ToolDef(
      'API Keys',
      '/api-keys',
      ['api_keys'],
      Icons.vpn_key_outlined,
      'api_keys',
      group: 'System',
    ),
    _ToolDef(
      'Webhooks',
      '/webhooks',
      ['webhooks'],
      Icons.webhook_outlined,
      'webhooks',
      group: 'System',
    ),
    _ToolDef(
      'Custom Actions',
      '/custom-actions',
      ['custom_actions'],
      Icons.bolt_outlined,
      'custom_actions',
      group: 'System',
    ),
    _ToolDef(
      'Audit Logs',
      '/audit-logs',
      ['audit_logs', 'logs'],
      Icons.receipt_long_outlined,
      'audit_logs',
      group: 'System',
    ),
    _ToolDef(
      'SSO Settings',
      '/settings/sso',
      [],
      Icons.login_outlined,
      'settings.sso',
      group: 'System',
      single: true,
    ),
    _ToolDef(
      'TTS Settings',
      '/tts/settings',
      [],
      Icons.record_voice_over_outlined,
      'settings.general',
      group: 'System',
      single: true,
    ),
    _ToolDef(
      'Widgets',
      '/widgets',
      ['widgets'],
      Icons.widgets_outlined,
      'analytics',
      group: 'System',
    ),
    _ToolDef(
      'Organization',
      '/org/settings',
      [],
      Icons.settings_outlined,
      'settings.general',
      group: 'System',
      single: true,
    ),
  ];

  List<_ToolDef> get visible => modules
      .where(
        (m) =>
            m.permission.isEmpty || widget.session.hasPermission(m.permission),
      )
      .toList();

  void open(_ToolDef tool) {
    if (tool.title == 'Dashboard') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DashboardScreen(repo: widget.repo)),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => buildManagementModuleScreen(
          repo: widget.repo,
          title: tool.title,
          path: tool.path,
          keys: tool.keys,
          icon: tool.icon,
          single: tool.single,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupsShown = groups
        .where((name) => visible.any((t) => t.group == name))
        .toList();
    final group = groupsShown.contains(selectedGroup)
        ? selectedGroup
        : groupsShown.firstOrNull;
    final tools = visible.where((tool) => tool.group == group).toList();
    final name = widget.session.displayName.trim().split(' ').first;
    final available = widget.session.user?['is_available'] == true;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(child: CodaitWordmark()),
                      ),
                    ),
                    if (widget.openAlerts != null)
                      IconButton(
                        tooltip: 'Calls and notifications',
                        onPressed: widget.openAlerts,
                        icon: const Icon(Icons.notifications_none_rounded),
                      ),
                    IconButton(
                      tooltip: 'Sign out',
                      onPressed: widget.session.logout,
                      icon: const Icon(Icons.logout_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  'Hello, $name.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: display(42),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        available
                            ? 'Available for calls'
                            : 'Unavailable for calls',
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    Switch(
                      value: available,
                      onChanged: (value) async {
                        try {
                          await widget.session.setAvailability(value);
                        } catch (_) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Could not change availability. Try again.',
                                ),
                              ),
                            );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (_, box) => GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: box.maxWidth > 720 ? 4 : 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: box.maxWidth > 720
                        ? 1.36
                        : box.maxWidth / 270,
                    children: [
                      _Shortcut(
                        'Chats',
                        Icons.chat_bubble_outline,
                        cobalt,
                        cream,
                        widget.openChats,
                      ),
                      _Shortcut(
                        'Calls',
                        Icons.phone_in_talk_outlined,
                        gold,
                        night,
                        widget.openCalls,
                      ),
                      _Shortcut(
                        'Contacts',
                        Icons.contacts_outlined,
                        violet,
                        plum,
                        widget.openContacts,
                      ),
                      _Shortcut(
                        'Dialler',
                        Icons.dialpad,
                        ice,
                        night,
                        widget.openDialer,
                      ),
                    ],
                  ),
                ),
                if (widget.openAlerts != null)
                  ListTile(
                    onTap: widget.openAlerts,
                    leading: const Icon(Icons.notifications_none),
                    title: const Text('Calls and notifications'),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                if (groupsShown.isNotEmpty) ...[
                  const SizedBox(height: 30),
                  Text('Workspace', style: display(32)),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: groupsShown.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final label = groupsShown[i];
                        return ChoiceChip(
                          label: Text(label),
                          selected: label == group,
                          onSelected: (_) =>
                              setState(() => selectedGroup = label),
                          selectedColor: cobalt,
                          backgroundColor: Colors.white,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            color: label == group ? Colors.white : night,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final tool in tools) ...[
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 6,
                      ),
                      leading: Icon(tool.icon),
                      title: Text(
                        tool.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      trailing: const Icon(Icons.arrow_forward, size: 20),
                      onTap: () => open(tool),
                    ),
                    const Divider(height: 1),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.title, this.icon, this.background, this.ink, this.open);
  final String title;
  final IconData icon;
  final Color background, ink;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) => Material(
    color: background,
    child: InkWell(
      onTap: open,
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: ink, size: 25),
                const Spacer(),
                Icon(Icons.arrow_outward, color: ink, size: 20),
              ],
            ),
            const Spacer(),
            Flexible(
              flex: 3,
              child: FittedBox(child: Text(title, style: display(30, ink))),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ToolDef {
  const _ToolDef(
    this.title,
    this.path,
    this.keys,
    this.icon,
    this.permission, {
    required this.group,
    this.single = false,
  });
  final String title, path, permission, group;
  final List<String> keys;
  final IconData icon;
  final bool single;
}
