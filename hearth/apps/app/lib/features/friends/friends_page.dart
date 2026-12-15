// L7, Friends (M4 spec §2.2; app.js 4686-4990): Online, All, Pending (incoming: Accept / Ignore; outgoing: Cancel
// request), Blocked (Unblock, through TRUST's ModerationActions), and "Add friend" by username. Each friend row has
// Message and a menu with View profile, the registry's items (TRUST: Verify, Report, Block) and Remove friend.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../app/shell/placeholders.dart';
import '../../core/lists/model.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../home/lists_ui.dart';
import '../profile/user_menu.dart';

enum FriendsTab { online, all, pending, blocked, add }

/// presence.js STATUS_LABEL.
String statusLabel(String? presence) => switch (presence) {
  'online' => 'Online',
  'idle' => 'Idle',
  'dnd' => 'Do not disturb',
  'invisible' => 'Invisible',
  _ => 'Offline',
};

class FriendsPage extends StatefulWidget {
  const FriendsPage({super.key, this.initial = FriendsTab.online});
  final FriendsTab initial;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage> {
  late FriendsTab _tab = widget.initial;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final phone = FormFactor.of(context).isPhone;
    final session = SessionScope.of(context);
    Widget tab(FriendsTab k, String label, {int badge = 0, bool primary = false}) {
      final on = _tab == k;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Semantics(
          selected: on,
          button: true,
          label: badge > 0 ? '$label, $badge' : label,
          onTap: () => setState(() => _tab = k),
          excludeSemantics: true,
          child: Material(
            color: primary && !on ? t.ok.withValues(alpha: .18) : (on ? t.active : Colors.transparent),
            borderRadius: BorderRadius.circular(Sizes.rSm),
            child: InkWell(
              key: Key('friends-tab-${k.name}'),
              borderRadius: BorderRadius.circular(Sizes.rSm),
              onTap: () => setState(() => _tab = k),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: s.rowLabelSmall.copyWith(color: primary && !on ? t.ok : (on ? t.text : t.text2)),
                    ),
                    if (badge > 0) ...[const SizedBox(width: 6), CountBadge(count: badge)],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return QueryBuilder<List<FriendItem>>(
      query: (q) => q.queries.friends(),
      builder: (context, all) {
        final pending = (all ?? const <FriendItem>[]).where((f) => f.type == 'incoming').length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneHeader(
              leading: phone
                  ? IconBtn(icon: CindrlyIcons.back, label: 'Back', onPressed: session.nav.back)
                  : Icon(CindrlyIcons.people, color: t.text2, size: 20),
              child: Text('Friends', style: s.title),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  tab(FriendsTab.online, 'Online'),
                  tab(FriendsTab.all, 'All'),
                  tab(FriendsTab.pending, 'Pending', badge: pending),
                  tab(FriendsTab.blocked, 'Blocked'),
                  tab(FriendsTab.add, 'Add friend', primary: true),
                ],
              ),
            ),
            Expanded(
              child: _tab == FriendsTab.add
                  ? const AddFriendForm()
                  : all == null
                  ? const SkeletonRows()
                  : FriendList(tab: _tab, all: all, onAdd: () => setState(() => _tab = FriendsTab.add)),
            ),
          ],
        );
      },
    );
  }
}

class FriendList extends StatefulWidget {
  const FriendList({super.key, required this.tab, required this.all, required this.onAdd});
  final FriendsTab tab;
  final List<FriendItem> all;
  final VoidCallback onAdd;

  @override
  State<FriendList> createState() => _FriendListState();
}

class _FriendListState extends State<FriendList> {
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
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: session.presence,
      builder: (context, live, _) {
        final q = _q.text.trim().toLowerCase();
        var list = switch (widget.tab) {
          FriendsTab.pending => widget.all.where((f) => f.type == 'incoming' || f.type == 'outgoing'),
          FriendsTab.blocked => widget.all.where((f) => f.type == 'blocked'),
          FriendsTab.online => widget.all.where(
            (f) => f.isFriend && presenceOf(live, f.person.id, f.person.presence) != 'offline',
          ),
          _ => widget.all.where((f) => f.isFriend),
        };
        if (q.isNotEmpty) {
          list = list.where(
            (f) => f.person.username.toLowerCase().contains(q) || f.person.shownName.toLowerCase().contains(q),
          );
        }
        final rows = list.toList();
        final label = switch (widget.tab) {
          FriendsTab.online => 'Online',
          FriendsTab.pending => 'Pending',
          FriendsTab.blocked => 'Blocked',
          _ => 'All friends',
        };
        final empty = switch (widget.tab) {
          FriendsTab.online => 'No friends are online right now.',
          FriendsTab.pending => 'No pending requests.',
          FriendsTab.blocked => 'You haven’t blocked anyone.',
          _ => 'No friends yet. Add someone by their username.',
        };
        return ListView(
          key: const Key('friend-list'),
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: TextField(
                key: const Key('friends-search'),
                controller: _q,
                style: s.small.copyWith(color: t.text),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search friends',
                  prefixIcon: Icon(CindrlyIcons.search, size: 16, color: t.muted),
                ),
              ),
            ),
            GroupLabel('$label — ${rows.length}'),
            if (rows.isEmpty)
              EmptyState(
                text: q.isNotEmpty ? 'No one matches that search.' : empty,
                action: widget.tab != FriendsTab.pending && widget.tab != FriendsTab.blocked && q.isEmpty
                    ? FilledButton(
                        key: const Key('friends-empty-add'),
                        onPressed: widget.onAdd,
                        child: const Text('Add friend'),
                      )
                    : null,
              ),
            for (final f in rows) FriendRow(item: f, presence: presenceOf(live, f.person.id, f.person.presence)),
          ],
        );
      },
    );
  }
}

class FriendRow extends StatelessWidget {
  const FriendRow({super.key, required this.item, required this.presence});
  final FriendItem item;
  final String presence;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final lists = listsOf(context);
    final p = item.person;
    final sub = switch (item.type) {
      'incoming' => 'Wants to be friends',
      'outgoing' => 'Request sent',
      'blocked' => 'Blocked',
      _ => p.customStatus ?? statusLabel(presence),
    };
    Widget small(String label, Key key, VoidCallback onTap, {bool primary = false}) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: primary
          ? FilledButton(key: key, onPressed: onTap, child: Text(label))
          : OutlinedButton(key: key, onPressed: onTap, child: Text(label)),
    );
    return ListRow(
      key: Key('friend-${p.username}'),
      label: p.shownName,
      subtitle: '${p.username} · $sub',
      height: 52,
      leading: PersonAvatar(person: p, size: 36),
      onTap: () => session.nav.openOverlay(ProfileLocation(p.id)),
      onMenu: item.isFriend ? (at) => showUserMenu(context, p, at: at) : null,
      trailing: switch (item.type) {
        'incoming' => [
          small(
            'Accept',
            Key('accept-${p.username}'),
            () => runAction(context, () => lists.acceptFriend(p.id)),
            primary: true,
          ),
          small('Ignore', Key('ignore-${p.username}'), () => runAction(context, () => lists.removeFriend(p.id))),
        ],
        'outgoing' => [
          small(
            'Cancel request',
            Key('cancel-${p.username}'),
            () => runAction(context, () => lists.removeFriend(p.id)),
          ),
        ],
        'blocked' => [
          small(
            'Unblock',
            Key('unblock-${p.username}'),
            () => runAction(context, () => session.service<ModerationActions>().unblock(p.id)),
          ),
        ],
        _ => [
          IconBtn(
            key: Key('message-${p.username}'),
            icon: CindrlyIcons.messages,
            label: 'Message',
            onPressed: () => runAction(context, () => lists.openDm(p.id)),
          ),
          IconBtn(
            key: Key('more-${p.username}'),
            icon: CindrlyIcons.more,
            label: 'More',
            onPressed: () => showUserMenu(context, p),
          ),
        ],
      },
    );
  }
}

/// "Add a friend": their username on this server; the server's answer is shown under the field.
class AddFriendForm extends StatefulWidget {
  const AddFriendForm({super.key});

  @override
  State<AddFriendForm> createState() => _AddFriendFormState();
}

class _AddFriendFormState extends State<AddFriendForm> {
  final _name = TextEditingController();
  String? _ok;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final u = _name.text.trim();
    setState(() {
      _busy = true;
      _ok = null;
      _error = null;
    });
    try {
      await listsOf(context).addFriend(u);
      if (!mounted) return;
      setState(() => _ok = 'Friend request sent to $u.');
      _name.clear();
    } catch (e) {
      if (mounted) setState(() => _error = describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      children: [
        Text('Add a friend', style: s.dialogTitle),
        const SizedBox(height: 6),
        Text('Type their username on this server. Usernames aren’t case-sensitive.', style: s.small),
        const SizedBox(height: 14),
        LabeledField(
          label: 'Username',
          controller: _name,
          fieldKey: const Key('add-friend-name'),
          hint: 'Enter a username',
          maxLength: 24,
          onSubmitted: (_) => _send(),
          error: _error,
        ),
        if (_ok != null)
          Text(
            _ok!,
            key: const Key('add-friend-ok'),
            style: s.small.copyWith(color: t.ok),
          ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: PrimaryButton(
            key: const Key('add-friend-send'),
            label: 'Send request',
            block: false,
            busy: _busy,
            onPressed: _send,
          ),
        ),
      ],
    );
  }
}
