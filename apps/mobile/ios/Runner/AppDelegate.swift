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
  private var voiceRecorder: AVAudioRecorder?
  private var voiceRecordingUrl: URL?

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

    // 4. iOS Native Voice Recorder Bridge (AVAudioRecorder MPEG4-AAC)
    let voiceRecorderChannel = FlutterMethodChannel(
      name: "app.dnkradio/voice_recorder",
      binaryMessenger: messenger
    )
    voiceRecorderChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String, !path.isEmpty else {
          result(FlutterError(code: "INVALID_ARGS", message: "Missing path", details: nil))
          return
        }
        do {
          try self.startVoiceRecording(path: path)
          result(true)
        } catch {
          self.cancelVoiceRecording()
          result(FlutterError(code: "RECORD_START_FAILED", message: error.localizedDescription, details: nil))
        }
      case "stop":
        result(self.stopVoiceRecording())
      case "cancel":
        self.cancelVoiceRecording()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func startVoiceRecording(path: String) throws {
    cancelVoiceRecording()
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord,
      mode: .default,
      options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker, .mixWithOthers]
    )
    try session.setActive(true)
    let url = URL(fileURLWithPath: path)
    let settings: [String: Any] = [
      AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
      AVSampleRateKey: 44100.0,
      AVNumberOfChannelsKey: 1,
      AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
      AVEncoderBitRateKey: 64000,
    ]
    let rec = try AVAudioRecorder(url: url, settings: settings)
    guard rec.prepareToRecord(), rec.record() else {
      throw NSError(domain: "app.dnkradio.voice", code: -1, userInfo: [NSLocalizedDescriptionKey: "AVAudioRecorder failed to start"])
    }
    self.voiceRecorder = rec
    self.voiceRecordingUrl = url
  }

  private func stopVoiceRecording() -> String? {
    guard let rec = self.voiceRecorder, let url = self.voiceRecordingUrl else {
      return nil
    }
    rec.stop()
    self.voiceRecorder = nil
    self.voiceRecordingUrl = nil
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    if size > 0 {
      return url.path
    }
    try? FileManager.default.removeItem(at: url)
    return nil
  }

  private func cancelVoiceRecording() {
    self.voiceRecorder?.stop()
    self.voiceRecorder = nil
    if let url = self.voiceRecordingUrl {
      try? FileManager.default.removeItem(at: url)
    }
    self.voiceRecordingUrl = nil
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
