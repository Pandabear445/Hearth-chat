// TRUST's reducers (M4 spec §8.5): key states. Moved here unchanged from sync.dart by SHELL in phase A; package
// TRUST owns this file from then on (KeyRunner takes `keys:state`, `user:update` keys, `wordfilter:changed`,
// `server:wordfilter`).
import '../registry.dart';

void registerTrustReducers(SyncRegistry r) {
  r.event('keys:state', (sync, data) async => sync.onKeyState?.call(asMap(data)));
}
