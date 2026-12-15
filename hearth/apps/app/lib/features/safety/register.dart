// TRUST's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, last. Until TRUST lands
// the stub ports SHELL provides stay (StubTrustPort says "unverified", moderation says "not in this version").
//
// What TRUST registers here (spec §2.5, §8.2, §8.6):
//   s.provide<TrustPort>(...), s.provide<TrustActions>(...), s.provide<ModerationActions>(...),
//   s.provide<ContentFilterPort>(...)
//   s.registries.routes.register<SafetyLocation>(...)                         S1 safety number
//   s.registries.settings.register(SettingsEntry(section: SettingsSection.privacy, ...))
//   s.registries.settings.addSlot(SettingsSection.about, ...)                 Terms (S9)
//   s.registries.appGates.register(AppGate(id: 'terms', order: 10, ...))      A11
//   s.registries.appGates.register(AppGate(id: 'welcome', order: 20, ...))    A15
//   s.registries.userActions / messageActions / headerSlots / composerGates / decorators
//   the account's GroupKeys (KeyRunner) replacing LegacyGroupKeys
import '../../app/contracts/contracts.dart';

void registerTrust(Session s) {}
