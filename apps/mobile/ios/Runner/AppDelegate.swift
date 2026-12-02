import AVFoundation
import CallKit
import Flutter
import PushKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let callController = CXCallController()
  private var activeCallUuid: UUID?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureBackgroundAudioSession()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()

    // 1. AVAudioSession Wired / Bluetooth Headset Mic Input Router
    let audioRouterChannel = FlutterMethodChannel(
      name: "app.dnkradio/audio_device_router",
      binaryMessenger: messenger
    )
    audioRouterChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "listAudioInputs":
        result(self.listAudioInputs())
      case "selectAudioInput":
        let args = call.arguments as? [String: Any]
        let uid = args?["id"] as? String ?? ""
        result(self.selectAudioInput(uid: uid))
      case "autoPreferHeadsetMic":
        result(self.autoPreferHeadsetMic())
      case "setAudioProfile":
        let args = call.arguments as? [String: Any]
        let musicStereo = args?["musicStereo"] as? Bool ?? false
        result(self.applyAudioProfile(musicStereo: musicStereo))
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 2. iOS CallKit / PushKit Live Seat Invitation & Lock-Screen Audio Keep-Alive Bridge
    let callKitChannel = FlutterMethodChannel(
      name: "app.dnkradio/voip_callkit",
      binaryMessenger: messenger
    )
    callKitChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "startLiveAudioSession":
        self.activeCallUuid = UUID()
        self.configureBackgroundAudioSession()
        result(true)
      case "endLiveAudioSession":
        self.activeCallUuid = nil
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 3. iOS System Notifications Bridge (DM + Live alerts outside app)
    let notifChannel = FlutterMethodChannel(
      name: "app.dnkradio/system_notifications",
      binaryMessenger: messenger
    )
    notifChannel.setMethodCallHandler { call, result in
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "checkPermission":
        center.getNotificationSettings { settings in
          let granted = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
          DispatchQueue.main.async {
            result(["granted": granted, "canAsk": settings.authorizationStatus == .notDetermined])
          }
        }
      case "requestPermission":
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "openSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
          }
        } else {
          result(false)
        }
      case "showAlert":
        let args = call.arguments as? [String: Any] ?? [:]
        let content = UNMutableNotificationContent()
        content.title = args["title"] as? String ?? "DNK Radio"
        content.body = args["body"] as? String ?? ""
        content.sound = .default
        let reqId = "\(args["id"] ?? UUID().uuidString)"
        let req = UNNotificationRequest(identifier: reqId, content: content, trigger: nil)
        center.add(req) { err in
          DispatchQueue.main.async { result(err == nil) }
        }
      case "updateQuickBar", "clearQuickBar":
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func applyAudioProfile(musicStereo: Bool) -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord,
        mode: musicStereo ? .default : .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
      )
      try session.setPreferredSampleRate(48_000)
      try session.setPreferredIOBufferDuration(0.01)
      try session.setActive(true)
      return true
    } catch {
      return false
    }
  }

  private func configureBackgroundAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord,
        mode: .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
      )
      try session.setActive(true)
    } catch {
      // Safe fallback when simulator has no hardware mic
    }
  }

  private func listAudioInputs() -> [[String: Any]] {
    let session = AVAudioSession.sharedInstance()
    let inputs = session.availableInputs ?? []
    let currentUid = session.currentRoute.inputs.first?.uid
    return inputs.map { desc in
      let kind: String
      switch desc.portType {
      case .headsetMic, .usbAudio:
        kind = "wired_headset"
      case .bluetoothHFP, .bluetoothLE:
        kind = "bluetooth_headset"
      default:
        kind = "builtin_mic"
      }
      return [
        "id": desc.uid,
        "label": desc.portName,
        "kind": kind,
        "selected": desc.uid == currentUid,
      ]
    }
  }

  private func selectAudioInput(uid: String) -> Bool {
    let session = AVAudioSession.sharedInstance()
    guard let match = session.availableInputs?.first(where: { $0.uid == uid }) else {
      return false
    }
    do {
      try session.setPreferredInput(match)
      return true
    } catch {
      return false
    }
  }

  private func autoPreferHeadsetMic() -> String? {
    let session = AVAudioSession.sharedInstance()
    let inputs = session.availableInputs ?? []
    if let wired = inputs.first(where: { $0.portType == .headsetMic || $0.portType == .usbAudio }) {
      try? session.setPreferredInput(wired)
      return wired.uid
    }
    if let bt = inputs.first(where: { $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE }) {
      try? session.setPreferredInput(bt)
      return bt.uid
    }
    return inputs.first?.uid
  }
}
