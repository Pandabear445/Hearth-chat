// L8, the member list (M4 spec §2.2; `.member-list`, app.js renderMembers): "Online — n" and "Offline — n", names by
// nickname, the owner's crown, the held-key badge TRUST reports, a filter, and each row's menu (the user menu with the
// server's context). Group chats show their members the same way.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../home/lists_ui.dart';
import '../profile/user_menu.dart';

class MemberList extends StatefulWidget {
  const MemberList({super.key, required this.serverId});
  final String serverId;

  @override
  State<MemberList> createState() => _MemberListState();
}

class _MemberListState extends State<MemberList> {
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    return QueryBuilder<List<MemberItem>>(
      id: widget.serverId,
      query: (q) => q.queries.members(widget.serverId),
      builder: (context, all) {
        if (all == null) return const SkeletonRows(count: 8);
        return ValueListenableBuilder<Map<String, String>>(
          valueListenable: session.presence,
          builder: (context, live, _) {
            final q = _q.text.trim().toLowerCase();
            final shown = q.isEmpty
                ? all
                : all
                      .where(
                        (m) => m.shownName.toLowerCase().contains(q) || m.person.username.toLowerCase().contains(q),
                      )
                      .toList();
            String pres(MemberItem m) => m.person.id == session.userId
                ? switch (m.person.status) {
                    'invisible' => 'offline',
                    final String st => st,
                    null => presenceOf(live, m.person.id, m.person.presence),
                  }
                : presenceOf(live, m.person.id, m.person.presence);
            final online = [
              for (final m in shown)
                if (pres(m) != 'offline') m,
            ];
            final offline = [
              for (final m in shown)
                if (pres(m) == 'offline') m,
            ];
            return ListView(
              key: const Key('member-list'),
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: TextField(
                    key: const Key('member-filter'),
                    controller: _q,
                    style: s.small.copyWith(color: t.text),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search members',
                      prefixIcon: Icon(CindrlyIcons.search, size: 16, color: t.muted),
                    ),
                  ),
                ),
                if (shown.isEmpty) const EmptyState(text: 'No one matches that search.'),
                if (online.isNotEmpty) GroupLabel('Online — ${online.length}'),
                for (final m in online) MemberRow(serverId: widget.serverId, item: m, presence: pres(m)),
                if (offline.isNotEmpty) GroupLabel('Offline — ${offline.length}'),
                for (final m in offline) MemberRow(serverId: widget.serverId, item: m, presence: 'offline'),
              ],
            );
          },
        );
      },
    );
  }
}

class MemberRow extends StatelessWidget {
  const MemberRow({super.key, required this.serverId, required this.item, required this.presence});
  final String serverId;
  final MemberItem item;
  final String presence;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final p = item.person;
    final offline = presence == 'offline';
    return Opacity(
      opacity: offline ? .55 : 1,
      child: ListRow(
        key: Key('member-${p.username}'),
        label: item.shownName,
        subtitle: (p.customStatus ?? '').isEmpty ? null : p.customStatus,
        height: 44,
        leading: PersonAvatar(person: p, size: 32),
        semanticsLabel: [
          item.shownName,
          if (item.owner) 'server owner',
          if (p.bot) 'bot',
          offline ? 'offline' : presence,
        ].join(', '),
        onTap: () => session.nav.openOverlay(ProfileLocation(p.id)),
        onMenu: (at) => showUserMenu(context, p, at: at, serverId: serverId),
        trailing: [
          if (item.owner)
            Tooltip(
              message: 'Server owner',
              child: Icon(Icons.workspace_premium_outlined, key: const Key('owner-crown'), size: 16, color: t.accent),
            ),
          _HeldBadge(serverId: serverId, userId: p.id),
        ],
      ),
    );
  }
}

/// TRUST's "key held" state for this member (the server holds their messages until a key is checked).
class _HeldBadge extends StatefulWidget {
  const _HeldBadge({required this.serverId, required this.userId});
  final String serverId, userId;

  @override
  State<_HeldBadge> createState() => _HeldBadgeState();
}

class _HeldBadgeState extends State<_HeldBadge> {
  StreamSubscription<bool>? _sub;
  bool _held = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final trust = SessionScope.of(context).service<TrustPort>();
    _sub = trust.watchHeld(widget.serverId, widget.userId).listen((h) {
      if (mounted && h != _held) setState(() => _held = h);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_held) return const SizedBox.shrink();
    final t = context.tokens;
    return Tooltip(
      message: 'Their new key is waiting to be checked',
      child: Icon(CindrlyIcons.shield, key: const Key('held-badge'), size: 16, color: t.danger),
    );
  }
}
