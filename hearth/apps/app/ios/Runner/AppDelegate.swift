import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    coverWindowsWhileInactive()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The view laid over each window while the app is inactive, so the App Switcher snapshot (which iOS keeps on
  /// disk) and a glance at the switcher never show a decrypted conversation.
  private static let privacyCoverTag = 0x4349_4e44

  private func coverWindowsWhileInactive() {
    let center = NotificationCenter.default
    center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { note in
      MainActor.assumeIsolated {
        guard let scene = note.object as? UIWindowScene else { return }
        for window in scene.windows where window.viewWithTag(AppDelegate.privacyCoverTag) == nil {
          let cover = UIView(frame: window.bounds)
          cover.backgroundColor = .systemBackground
          cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
          cover.tag = AppDelegate.privacyCoverTag
          window.addSubview(cover)
        }
      }
    }
    center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
      MainActor.assumeIsolated {
        guard let scene = note.object as? UIWindowScene else { return }
        for window in scene.windows {
          window.viewWithTag(AppDelegate.privacyCoverTag)?.removeFromSuperview()
        }
      }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
