import Flutter
import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let iosCalls = IOSStandardCalls()
  private static let apnsErrorKey = "apns_last_error"
  private static let apnsTokenLenKey = "apns_last_token_len"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if FirebaseApp.app() == nil {
      FirebaseApp.configure()
    }
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    UserDefaults.standard.removeObject(forKey: Self.apnsErrorKey)
    UserDefaults.standard.set(deviceToken.count, forKey: Self.apnsTokenLenKey)
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    UserDefaults.standard.set(error.localizedDescription, forKey: Self.apnsErrorKey)
    NSLog("[APNs] Failed to register for remote notifications: \(error.localizedDescription)")
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    iosCalls.register(engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(
      name: "com.message.pro.com/apns_diagnostics",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      if call.method == "getApnsStatus" {
        result([
          "apnsError": UserDefaults.standard.string(forKey: Self.apnsErrorKey) ?? "",
          "apnsTokenLen": UserDefaults.standard.integer(forKey: Self.apnsTokenLenKey),
        ])
      } else if call.method == "reRegisterApns" {
        DispatchQueue.main.async {
          UIApplication.shared.registerForRemoteNotifications()
        }
        result(true)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
