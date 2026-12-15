// L11, Settings → Notifications (M4 spec §2.2): each server's level (All messages / Only @mentions / Nothing), stored
// on the server (PUT /me/notify/:target) so the web and other devices follow it, and how many channels and
// conversations have their own level. Channel and DM levels are set from their rows' menus.
import 'package:material_ui/material_ui.dart';

import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../channels/server_menu.dart';
import '../servers/rail.dart' show ServerInitials;
import '../settings/settings_view.dart';
import 'lists_ui.dart';

String levelLabel(String choice, {bool server = false}) => switch (choice) {
  'mentions' => 'Only @mentions',
  'none' || 'muted' => 'Nothing',
  'all' => 'All messages',
  _ => server ? 'All messages' : 'Use server default',
};

class NotifySettings extends StatelessWidget {
  const NotifySettings({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return QueryBuilder<Map<String, NotifyPref>>(
      id: 'prefs',
      query: (q) => q.queries.notifyPrefs(),
      builder: (context, prefs) => QueryBuilder<List<RailServer>>(
        id: 'rail',
        query: (q) => q.queries.rail(),
        builder: (context, servers) {
          if (prefs == null || servers == null) return const SkeletonRows(count: 4, avatar: false);
          final own = prefs.keys.where((k) => !k.startsWith('s:')).length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsGroup(
                title: 'Servers',
                hint: 'Your choices are kept on the server, so your other devices and the web app follow them.',
                children: [
                  if (servers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text('You haven’t joined any servers yet.', style: s.small),
                    ),
                  for (final r in servers)
                    ListTile(
                      key: Key('notify-server-${r.id}'),
                      minTileHeight: 48,
                      leading: SizedBox.square(dimension: 32, child: ServerInitials(name: r.name, size: 32)),
                      title: Text(r.name, style: s.rowLabel, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        levelLabel(choiceOf(prefs[NotifyTarget.server(r.id)]), server: true),
                        style: s.meta,
                      ),
                      trailing: Icon(CindrlyIcons.chevronRight, color: t.muted),
                      onTap: () => showNotifyLevel(
                        context,
                        NotifyTarget.server(r.id),
                        prefs[NotifyTarget.server(r.id)],
                        title: r.name,
                        server: true,
                      ),
                    ),
                ],
              ),
              SettingsGroup(
                title: 'Channels and conversations',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      own == 0
                          ? 'No channel or conversation has its own level. Right-click or long-press one to set it.'
                          : '$own ${own == 1 ? 'channel or conversation has' : 'channels and conversations have'} '
                                'their own level. Right-click or long-press one to change it.',
                      key: const Key('notify-overrides'),
                      style: s.small,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
