// MESSAGES's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, after LISTS. Until
// MESSAGES lands this registers nothing and SHELL's placeholder shows in the conversation pane.
//
// What MESSAGES registers here (spec §2.3, §8.2):
//   s.registries.panes.main((l) => l is ChannelLocation || l is DmLocation || l is GroupLocation ||
//       l is MessageLocation, ...)        M1 conversation (header, list, composer)
//   The header's member toggle calls ShellScope.of(context).toggleMembers().
//   It reads TRUST through s.service<TrustPort>(), s.service<ContentFilterPort>(), the composer gates
//   (s.registries.composerGates), header slots (s.registries.headerSlots) and decorators (s.registries.decorators),
//   and LISTS through s.service<ListsActions>().
import '../../app/contracts/contracts.dart';

void registerMessages(Session s) {}
