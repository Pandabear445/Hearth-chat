// Session start (M4 spec §8.3): SHELL's defaults first, then the packages in a fixed order, so a package's
// registration replaces SHELL's placeholder for the same slot.
import '../core/calls/call_hook.dart';
import '../core/push/push_hook.dart';
import '../features/auth/step_up_dialog.dart';
import '../features/home/register.dart';
import '../features/messages/register.dart';
import '../features/safety/register.dart';
import '../features/settings/settings_sections.dart';
import '../src/rust/api/smoke.dart' as smoke;
import 'contracts/contracts.dart';

/// SHELL's own registrations: the A8 step-up, the settings sections, the M5/M6 hooks.
void registerShell(Session s, {CoreVersion? coreVersion}) {
  s.provide<StepUp>(AccountStepUp.forAccount(s.account, () async => (await s.db.getMeta('me.totp')) == '1'));
  s.provide<PushHook>(const NoPush());
  s.provide<CallHook>(const NoCalls());
  registerShellSettings(s, coreVersion: coreVersion);
}

/// The whole order, used by the app (AppServices.open) and by the flow test.
void registerPackages(Session s) {
  registerShell(s, coreVersion: smoke.coreVersion);
  registerLists(s);
  registerMessages(s);
  registerTrust(s);
}
