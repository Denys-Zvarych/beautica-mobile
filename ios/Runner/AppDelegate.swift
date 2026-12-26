import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerNotificationTrayChannel(engineBridge)
  }

  // Phase 635 — counterpart of the Android `notification_tray` channel
  // (lib/core/push/notification_tray_provider.dart).
  private func registerNotificationTrayChannel(_ engineBridge: FlutterImplicitEngineBridge) {
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "NotificationTray") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "com.beautica.beautica_mobile/notification_tray",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "cancelAll":
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        if #available(iOS 16.0, *) {
          UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
        } else {
          UIApplication.shared.applicationIconBadgeNumber = 0
        }
        result(nil)
      case "openNotificationSettings":
        DispatchQueue.main.async {
          let urlString: String
          if #available(iOS 16.0, *) {
            urlString = UIApplication.openNotificationSettingsURLString
          } else {
            urlString = UIApplication.openSettingsURLString
          }
          if let url = URL(string: urlString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
          }
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
