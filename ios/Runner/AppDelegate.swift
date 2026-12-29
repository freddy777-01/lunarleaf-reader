import Flutter
import LocalAuthentication
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var externalFileChannel: FlutterMethodChannel?
  private var oauthRedirectChannel: FlutterMethodChannel?
  private var pendingExternalLaunch: String?
  private var pendingOAuthRedirect: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      handleIncomingUrl(url)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    handleIncomingUrl(url)
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    // Biometric authentication channel (Face ID / Touch ID)
    let bioChannel = FlutterMethodChannel(
      name: "com.lunarleaf/biometrics",
      binaryMessenger: messenger
    )
    bioChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "canCheckBiometrics":
        let ctx = LAContext()
        var err: NSError?
        result(ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err))
      case "authenticate":
        let args = call.arguments as? [String: Any]
        let reason = (args?["reason"] as? String) ?? "Authenticate to unlock LunarLeaf Reader"
        let ctx = LAContext()
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, _ in
          DispatchQueue.main.async {
            result(ok)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // OAuth deep-link redirect channel
    oauthRedirectChannel = FlutterMethodChannel(
      name: "com.lunarleaf/oauth_redirect",
      binaryMessenger: messenger
    )
    oauthRedirectChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "consumePendingRedirectUrl" {
        let url = self?.pendingOAuthRedirect
        self?.pendingOAuthRedirect = nil
        result(url)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    // External OS Open-With & Widget deep-link channel
    externalFileChannel = FlutterMethodChannel(
      name: "com.lunarleaf/external_file",
      binaryMessenger: messenger
    )
    externalFileChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "consumePendingExternalLaunch" {
        let payload = self?.pendingExternalLaunch
        self?.pendingExternalLaunch = nil
        result(payload)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    // Home Screen Widget snapshot sync channel
    let widgetChannel = FlutterMethodChannel(
      name: "com.lunarleaf/home_widgets",
      binaryMessenger: messenger
    )
    widgetChannel.setMethodCallHandler { call, result in
      if call.method == "updateWidgets" {
        if let args = call.arguments as? [String: Any],
           let payloadJson = args["payloadJson"] as? String {
          let defaults = UserDefaults(suiteName: "group.com.lunarleaf.reader") ?? UserDefaults.standard
          defaults.set(payloadJson, forKey: "lunarleaf_widget_snapshot")
          defaults.synchronize()
          #if canImport(WidgetKit)
          if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
          }
          #endif
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleIncomingUrl(_ url: URL) {
    if url.scheme == "lunarleaf" {
      if url.host == "oauth" {
        let str = url.absoluteString
        pendingOAuthRedirect = str
        oauthRedirectChannel?.invokeMethod("onOAuthRedirect", arguments: str)
      } else {
        let str = url.absoluteString
        pendingExternalLaunch = str
        externalFileChannel?.invokeMethod("onExternalLaunch", arguments: str)
      }
      return
    }

    if url.isFileURL {
      let localPath = copyIncomingFileToAppDocs(url) ?? url.path
      pendingExternalLaunch = localPath
      externalFileChannel?.invokeMethod("onExternalLaunch", arguments: localPath)
    }
  }

  private func copyIncomingFileToAppDocs(_ url: URL) -> String? {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }
    guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
      return nil
    }
    let booksDir = docs.appendingPathComponent("books", isDirectory: true)
    try? FileManager.default.createDirectory(at: booksDir, withIntermediateDirectories: true)
    let dest = booksDir.appendingPathComponent(url.lastPathComponent)
    if FileManager.default.fileExists(atPath: dest.path) {
      return dest.path
    }
    do {
      try FileManager.default.copyItem(at: url, to: dest)
      return dest.path
    } catch {
      return nil
    }
  }
}
