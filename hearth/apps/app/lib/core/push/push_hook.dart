// M5's seam for system notifications (M4 spec §9): registered per session at start, unregistered at sign-out. M4
// ships the no-op; M5 replaces it (APNs, FCM/UnifiedPush, desktop notifications).
import '../../app/contracts/session.dart';

abstract class PushHook {
  Future<void> register(Session s);
  Future<void> unregister(Session s);
}

class NoPush implements PushHook {
  const NoPush();
  @override
  Future<void> register(Session s) async {}
  @override
  Future<void> unregister(Session s) async {}
}
