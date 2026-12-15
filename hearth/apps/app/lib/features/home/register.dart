// LISTS's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, after SHELL's defaults and
// before MESSAGES and TRUST. Until LISTS lands this registers nothing and SHELL's placeholders show.
//
// What LISTS registers here (spec §2.2, §8.2):
//   s.registries.panes.rail(...)            L1 server rail
//   s.registries.panes.sidebar(...)         L3 channel list / L4 DM list (with the 52 px head)
//   s.registries.panes.members(...)         L8 member panel
//   s.registries.panes.main(matches, ...)   L2 home, friends, server home
//   s.registries.panes.phoneTab(PhoneTab.home / .messages / .inbox, ...)
//   s.registries.panes.userPanel(...)       optional: the user panel with status (else SHELL's)
//   s.registries.settings.register(SettingsEntry(section: SettingsSection.myProfile / .notifications, ...))
//   s.registries.routes.register<ProfileLocation>(...), register<InviteLocation>(...)
//   s.provide<ListsActions>(...)            replaces StubListsActions
//   s.sync reducers: lib/core/sync/reducers/lists.dart (already registered by Sync's defaults)
import '../../app/contracts/contracts.dart';

void registerLists(Session s) {}
