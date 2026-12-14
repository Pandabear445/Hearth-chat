// M0 size probe for the iOS Notification Service Extension with the Rust core linked in. Not shipped: milestone M5
// builds the real extension from hearth/mobile/ios-native/NotificationService and calls the core the same way.
// build.sh compiles it twice, with and without the core (CINDRLY_RUST), to show what the core adds.
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        #if CINDRLY_RUST
            if let version = cindrly_core_version() {
                content.subtitle = String(cString: version)
            }
            // The real extension gets its key from the shared Keychain; this only keeps the decrypt path linked.
            if let sealed = request.content.userInfo["sealed"] as? String {
                var key = [UInt8](repeating: 0, count: 32)
                var out = [UInt8](repeating: 0, count: 4096)
                let n = cindrly_open_sealed(&key, sealed, &out, out.count)
                if n >= 0 {
                    content.body = String(decoding: out[0..<Int(n)], as: UTF8.self)
                }
            }
        #endif
        contentHandler(content)
    }
}
