// L13, the status line over SHELL's user panel: the account's own status and custom status; tapping it opens the
// status menu (Online, Idle, Do not disturb, Invisible).
import 'package:material_ui/material_ui.dart';

import '../../app/contracts/contracts.dart';
import '../../app/shell/accounts_ui.dart';
import '../../core/lists/model.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import '../friends/friends_page.dart' show statusLabel;
import '../profile/profile_settings.dart';
import 'lists_ui.dart';

class ListsUserPanel extends StatelessWidget {
  const ListsUserPanel({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [StatusLine(), UserPanel()],
  );
}

class StatusLine extends StatelessWidget {
  const StatusLine({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final t = context.tokens;
    final s = CindrlyText(t);
    return QueryBuilder<Person?>(
      id: session.userId,
      query: (q) => q.queries.person(session.userId),
      builder: (context, me) {
        final status = me?.status ?? 'online';
        final custom = me?.customStatus ?? '';
        final text = custom.isEmpty ? statusLabel(status) : custom;
        return Semantics(
          button: true,
          label: 'Status: ${statusLabel(status)}${custom.isEmpty ? '' : ', $custom'}. Change status',
          onTap: () => showStatusMenu(context),
          excludeSemantics: true,
          child: Material(
            color: t.s2.withValues(alpha: .6),
            child: InkWell(
              key: const Key('status-line'),
              onTapUp: (d) => showStatusMenu(context, at: d.globalPosition),
              onTap: () {},
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.line)),
                ),
                child: Row(
                  children: [
                    PresenceDot(state: status == 'invisible' ? 'offline' : status, size: 8),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(text, style: s.meta, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
