// What LISTS' screens share: the service lookup, list rows in the web's `.nav-row` shape (38 px, radius 9, padding
// 10), group labels, avatars with live presence, adaptive menus (a popup at the pointer on desktop, an action sheet
// with 44 px rows on phones), and the short times the lists show.
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/errors.dart';
import '../../core/lists/lists_service.dart';
import '../../core/lists/model.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../../ui/widgets/dialogs.dart';
import '../../ui/widgets/toaster.dart';

/// The session's LISTS service.
ListsService listsOf(BuildContext context) => SessionScope.of(context).service<ListsService>();

/// The clock the lists format times against (goldens fix it; registerLists provides the real one).
class ListsClockScope extends InheritedWidget {
  const ListsClockScope({super.key, required this.clock, required super.child});
  final DateTime Function() clock;

  static DateTime now(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<ListsClockScope>()?.clock ?? DateTime.now)();

  @override
  bool updateShouldNotify(ListsClockScope old) => old.clock != clock;
}

/// showCindrlyModal for LISTS's dialogs: they open on the app's root navigator, above the session, so the session
/// (and the lists' clock) are carried into them.
Future<T?> showListsModal<T>(BuildContext context, {required String title, required WidgetBuilder builder}) {
  final session = SessionScope.of(context);
  final clock = context.getInheritedWidgetOfExactType<ListsClockScope>()?.clock ?? DateTime.now;
  return showCindrlyModal<T>(
    context,
    title: title,
    builder: (c) => SessionScope(
      session: session,
      child: ListsClockScope(
        clock: clock,
        child: Builder(builder: builder),
      ),
    ),
  );
}

/// Runs [f], showing its failure as an error toast in the server's (or the app's) words.
Future<bool> runAction(BuildContext context, Future<void> Function() f) async {
  final toaster = Toaster.maybeOf(context);
  try {
    await f();
    return true;
  } on UserFacingError catch (e) {
    toaster?.error(e.message);
  } catch (e) {
    toaster?.error(describe(e));
  }
  return false;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The DM list's time: "3:04 PM" today, "Yesterday", then "Dec 3" (with the year when it isn't this year).
String shortTime(int ms, DateTime now) {
  if (ms <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: now.isUtc);
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }
  if (diff == 1) return 'Yesterday';
  return t.year == now.year ? '${_months[t.month - 1]} ${t.day}' : '${_months[t.month - 1]} ${t.day}, ${t.year}';
}

/// The group label above a list section (`.group-label`).
class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key, this.trailing, this.onTap, this.expanded});
  final String text;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// A collapsible category's state (draws the chevron).
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final label = Row(
      children: [
        if (expanded != null) Icon(expanded! ? Icons.expand_more : Icons.chevron_right, size: 14, color: t.muted),
        if (expanded != null) const SizedBox(width: 2),
        Expanded(
          child: Text(text.toUpperCase(), style: CindrlyText(t).groupLabel, overflow: TextOverflow.ellipsis),
        ),
        ?trailing,
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 14, 6, 4),
      child: onTap == null
          ? Semantics(header: true, child: label)
          : Semantics(
              button: true,
              expanded: expanded,
              label: text,
              onTap: onTap,
              excludeSemantics: true,
              child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(Sizes.rXs), child: label),
            ),
    );
  }
}

/// One row of a list: [leading], [label] (bold when [unread]), [trailing]; dimmed when [muted]; highlighted when
/// [selected]. Long-press and right-click open [onMenu].
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.label,
    this.leading,
    this.subtitle,
    this.trailing = const [],
    this.selected = false,
    this.unread = false,
    this.muted = false,
    this.onTap,
    this.onMenu,
    this.semanticsLabel,
    this.enabled = true,
    this.height,
  });
  final String label;
  final Widget? leading;
  final String? subtitle;
  final List<Widget> trailing;
  final bool selected, unread, muted, enabled;
  final VoidCallback? onTap;
  final void Function(Offset? at)? onMenu;
  final String? semanticsLabel;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final phone = FormFactor.of(context).isPhone;
    final minH = height ?? (subtitle != null ? 44.0 : (phone || isTouchPlatform ? Sizes.phoneTouchTarget : Sizes.rowH));
    final colour = selected || unread ? t.text : t.text2;
    final row = Container(
      constraints: BoxConstraints(minHeight: minH),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: [
          if (leading != null) ...[ExcludeSemantics(child: leading!), const SizedBox(width: 10)],
          Expanded(
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.rowLabelSmall.copyWith(
                      color: colour,
                      fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                      fontVariations: [FontVariation('wght', unread ? 700 : 600)],
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: s.meta),
                ],
              ),
            ),
          ),
          // The row's own buttons stay reachable by screen readers (the row's label covers the rest).
          ...trailing,
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: semanticsLabel ?? label,
      child: Opacity(
        opacity: muted || !enabled ? .55 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          child: Material(
            color: selected ? t.active : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: GestureDetector(
              onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                hoverColor: t.hover,
                onTap: enabled ? onTap : null,
                onLongPress: onMenu == null ? null : () => onMenu!(null),
                child: row,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The white unread dot of a row or tile.
class UnreadDot extends StatelessWidget {
  const UnreadDot({super.key, this.size = 8});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Unread',
    child: Container(
      key: const Key('unread-dot'),
      width: size,
      height: size,
      decoration: BoxDecoration(color: context.tokens.text, shape: BoxShape.circle),
    ),
  );
}

/// The presence shown for [userId]: the session's live map (user:presence), else what was stored.
String presenceOf(Map<String, String> live, String userId, String? stored) => live[userId] ?? stored ?? 'offline';

/// An avatar with the live presence dot ([showPresence]).
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.person, this.size = 32, this.showPresence = true});
  final Person person;
  final double size;
  final bool showPresence;

  @override
  Widget build(BuildContext context) {
    if (!showPresence) return CindrlyAvatar(name: person.shownName, id: person.id, size: size);
    final s = SessionScope.of(context);
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: s.presence,
      builder: (context, live, _) {
        var p = presenceOf(live, person.id, person.presence);
        // Your own dot follows your chosen status (Invisible shows as offline).
        if (person.id == s.userId && person.status != null) {
          p = person.status == 'invisible' ? 'offline' : person.status!;
        }
        return CindrlyAvatar(name: person.shownName, id: person.id, size: size, presence: p);
      },
    );
  }
}

/// Two or three avatars stacked (group chats).
class StackedAvatars extends StatelessWidget {
  const StackedAvatars({super.key, required this.people, this.size = 32});
  final List<Person> people;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(2).toList();
    if (shown.isEmpty) return CindrlyAvatar(name: '?', size: size);
    if (shown.length == 1) return CindrlyAvatar(name: shown.first.shownName, id: shown.first.id, size: size);
    final small = size * .7;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: CindrlyAvatar(name: shown[0].shownName, id: shown[0].id, size: small),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: context.tokens.s1, width: 2),
              ),
              child: CindrlyAvatar(name: shown[1].shownName, id: shown[1].id, size: small),
            ),
          ),
        ],
      ),
    );
  }
}

/// One item of a list menu.
class MenuItemSpec {
  const MenuItemSpec(this.label, this.onTap, {this.icon, this.danger = false, this.checked, this.key});
  final String label;
  final Future<void> Function() onTap;
  final IconData? icon;
  final bool danger;

  /// A choice's tick (notification levels).
  final bool? checked;
  final Key? key;
}

/// A divider between menu groups.
const MenuItemSpec menuDivider = MenuItemSpec('', _noop);
Future<void> _noop() async {}

/// A menu: at [at] on desktop and tablets (right-click), else an action sheet (phones) or a small dialog.
Future<void> showListMenu(BuildContext context, List<MenuItemSpec> items, {Offset? at, String? title}) async {
  final t = context.tokens;
  final s = CindrlyText(t);
  final phone = FormFactor.of(context).isPhone;
  final visible = items.where((i) => i.label.isNotEmpty || identical(i, menuDivider)).toList();
  Widget row(BuildContext c, MenuItemSpec i, {required bool sheet}) => ListTile(
    key: i.key,
    dense: !sheet,
    minTileHeight: sheet ? 44 : 36,
    leading: i.checked != null
        ? Icon(
            i.checked! ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            size: 18,
            color: i.checked! ? t.accentInk : t.muted,
          )
        : (i.icon == null ? null : Icon(i.icon, size: 18, color: i.danger ? t.danger : t.text2)),
    title: Text(i.label, style: s.rowLabelSmall.copyWith(color: i.danger ? t.danger : t.text)),
    onTap: () {
      Navigator.of(c).pop();
      // The sheet's context is gone once it is popped: the action runs (and reports) from the caller's.
      unawaitedAction(context, i.onTap);
    },
  );
  if (at == null || phone) {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height - 12),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(title, style: CindrlyText(c.tokens).dialogTitle),
                ),
              for (final i in visible)
                identical(i, menuDivider) ? Divider(height: 9, color: t.line) : row(c, i, sheet: true),
            ],
          ),
        ),
      ),
    );
    return;
  }
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  await showMenu<void>(
    context: context,
    position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
    items: [
      for (final i in visible)
        identical(i, menuDivider)
            ? const PopupMenuDivider()
            : PopupMenuItem<void>(
                key: i.key,
                height: 36,
                onTap: () => unawaitedAction(context, i.onTap),
                child: Row(
                  children: [
                    if (i.checked != null)
                      Icon(
                        i.checked! ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        size: 16,
                        color: i.checked! ? t.accentInk : t.muted,
                      )
                    else if (i.icon != null)
                      Icon(i.icon, size: 16, color: i.danger ? t.danger : t.text2),
                    if (i.checked != null || i.icon != null) const SizedBox(width: 10),
                    Text(i.label, style: s.rowLabelSmall.copyWith(color: i.danger ? t.danger : t.text)),
                  ],
                ),
              ),
    ],
  );
}

/// Starts [f] after the menu closed, reporting a failure as a toast.
void unawaitedAction(BuildContext context, Future<void> Function() f) {
  final toaster = Toaster.maybeOf(context);
  f().catchError((Object e) {
    toaster?.error(describe(e));
  });
}

/// The notification-level choices for a target, as the web's menus word them.
List<MenuItemSpec> notifyChoices(
  BuildContext context,
  String target,
  NotifyPref? pref, {
  bool server = false,
  bool inherit = true,
}) {
  final current = choiceOf(pref);
  final lists = listsOf(context);
  // A server's "All messages" is its default (the web sends 'default' for it).
  MenuItemSpec c(String value, String label) => MenuItemSpec(
    label,
    () => lists.setNotify(target, server && value == 'all' ? 'default' : value),
    checked: current == value || (value == 'all' && (server || !inherit) && current == 'default'),
    key: Key('notify-$value'),
  );
  return [
    if (inherit && !server) c('default', target.startsWith('c:') ? 'Use server default' : 'Default'),
    c('all', 'All messages'),
    c('mentions', 'Only @mentions'),
    c('none', 'Nothing'),
  ];
}

/// Builds from one of the LISTS queries: the stream is made once per [id] (a server, a user) and kept across
/// rebuilds, so a rebuild never loses the last rows.
class QueryBuilder<T> extends StatefulWidget {
  const QueryBuilder({super.key, required this.query, required this.builder, this.id = ''});
  final Stream<T> Function(ListsService lists) query;
  final Widget Function(BuildContext context, T? data) builder;

  /// What the query is about; a different one makes a new query.
  final Object id;

  @override
  State<QueryBuilder<T>> createState() => _QueryBuilderState<T>();
}

class _QueryBuilderState<T> extends State<QueryBuilder<T>> {
  Stream<T>? _stream;
  Object? _for;
  T? _last;
  Object? _reported;

  @override
  Widget build(BuildContext context) {
    if (_stream == null || _for != widget.id) {
      _stream = widget.query(listsOf(context));
      _for = widget.id;
      _last = null;
    }
    return StreamBuilder<T>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasData) _last = snap.data;
        if (snap.hasError && !identical(snap.error, _reported)) {
          // A failed read keeps the last rows on screen; the failure is reported, not shown as an empty list.
          _reported = snap.error;
          FlutterError.reportError(
            FlutterErrorDetails(exception: snap.error!, stack: snap.stackTrace, library: 'lists'),
          );
        }
        return widget.builder(context, _last);
      },
    );
  }
}
