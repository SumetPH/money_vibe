import AuthenticationServices
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let googleLogin = GoogleLoginBrowser()
    let googleChannel = FlutterMethodChannel(
      name: "money_vibe/google_login",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    googleChannel.setMethodCallHandler(googleLogin.handle)
    let installationChannel = FlutterMethodChannel(
      name: "money_vibe/installation",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    installationChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "getInstallationId":
        // ponytail: bundle relocation identifies installs; verify with the IPA installer in use.
        result(Bundle.main.bundleURL.resolvingSymlinksInPath().path)
      case "clearAppIconBadge":
        self.clearAppIconBadge(result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let appIconChannel = FlutterMethodChannel(
      name: "money_vibe/app_icon",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    appIconChannel.setMethodCallHandler { call, result in
      guard call.method == "setDarkIcon" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // primary icon = AppIconDark, alternate "AppIcon" = light
      let isDark = call.arguments as? Bool ?? true
      let target: String? = isDark ? nil : "AppIcon"
      let app = UIApplication.shared
      guard app.supportsAlternateIcons, app.alternateIconName != target else {
        result(nil)
        return
      }
      app.setAlternateIconName(target) { error in
        if let error = error {
          result(FlutterError(code: "set_icon_failed", message: error.localizedDescription, details: nil))
        } else {
          result(nil)
        }
      }
    }
  }

  private func clearAppIconBadge(result: @escaping FlutterResult) {
    guard #available(iOS 16.0, *) else {
      UIApplication.shared.applicationIconBadgeNumber = 0
      result(nil)
      return
    }
    UNUserNotificationCenter.current().setBadgeCount(0) { error in
      DispatchQueue.main.async {
        if let error = error {
          result(FlutterError(code: "clear_badge_failed", message: error.localizedDescription, details: nil))
        } else {
          result(nil)
        }
      }
    }
  }
}

private final class GoogleLoginBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
  private var session: ASWebAuthenticationSession?
  private var completion: FlutterResult?
  private var anchor: UIWindow?
  private var attempt: UUID?

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    anchor ?? ASPresentationAnchor()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      guard session == nil, let raw = call.arguments as? String,
            let url = URL(string: raw), url.scheme == "https",
            let window = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene }).compactMap({ $0.keyWindow }).first
      else {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      // Dart receives the loopback callback and closes this sheet after the redirect.
      let id = UUID()
      attempt = id
      let browser = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) {
        [weak self] _, error in
        guard let self, self.attempt == id else { return }
        let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
        self.finish(cancelled ? nil : FlutterError(code: "failed", message: nil, details: nil))
      }
      anchor = window
      completion = result
      session = browser
      browser.presentationContextProvider = self
      if !browser.start() {
        finish(FlutterError(code: "start_failed", message: nil, details: nil))
      }
    case "close":
      let browser = session
      finish(nil)
      browser?.cancel()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func finish(_ error: FlutterError?) {
    attempt = nil
    session = nil
    anchor = nil
    let result = completion
    completion = nil
    result?(error)
  }
}
