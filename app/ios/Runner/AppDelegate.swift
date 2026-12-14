import AVFoundation
import Flutter
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let audio = DeviceAudio()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "bid.stephen.aitutor/device_audio",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler(audio.handle)
  }
}

private final class DeviceAudio: NSObject, AVAudioPlayerDelegate {
  private let locales = ["zh-HK", "zh-CN", "en-US"]
  private let engine = AVAudioEngine()
  private let synthesizer = AVSpeechSynthesizer()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var speechReply: FlutterResult?
  private var turn: UUID?
  private var timeout: DispatchWorkItem?
  private var tapInstalled = false
  private var player: AVAudioPlayer?
  private var playReply: FlutterResult?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(stopAll), name: UIScene.willDeactivateNotification, object: nil
    )
  }

  func handle(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "available":
      checkAvailability(call.arguments as? String, reply)
    case "listen":
      listen(args?["locale"] as? String, args?["millis"] as? Int ?? 0, reply)
    case "stop":
      endRecording()
      reply(nil)
    case "cancel":
      finishSpeech("")
      reply(nil)
    case "speak":
      reply(speak(args?["locale"] as? String, args?["text"] as? String))
    case "stopSpeaking":
      synthesizer.stopSpeaking(at: .immediate)
      reply(nil)
    case "playWave":
      let audio = (args?["bytes"] ?? call.arguments) as? FlutterStandardTypedData
      playWave(audio?.data, (args?["rate"] as? NSNumber)?.floatValue ?? 1, reply)
    case "stopWave":
      finishPlayback(true)
      reply(nil)
    default:
      reply(FlutterMethodNotImplemented)
    }
  }

  private func recognizer(_ locale: String?) -> SFSpeechRecognizer? {
    guard let locale, locales.contains(locale),
          let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)),
          recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else { return nil }
    return recognizer
  }

  private var microphoneGranted: Bool {
    if #available(iOS 17.0, *) { return AVAudioApplication.shared.recordPermission == .granted }
    return AVAudioSession.sharedInstance().recordPermission == .granted
  }

  private func checkAvailability(_ locale: String?, _ reply: @escaping FlutterResult) {
    guard recognizer(locale) != nil else { reply(false); return }
    let checkMicrophone: (SFSpeechRecognizerAuthorizationStatus) -> Void = { status in
      DispatchQueue.main.async {
        guard status == .authorized else { reply(false); return }
        if self.microphoneGranted { reply(true); return }
        let respond: (Bool) -> Void = { granted in
          DispatchQueue.main.async { reply(granted) }
        }
        if #available(iOS 17.0, *) {
          AVAudioApplication.requestRecordPermission(completionHandler: respond)
        } else {
          AVAudioSession.sharedInstance().requestRecordPermission(respond)
        }
      }
    }
    let status = SFSpeechRecognizer.authorizationStatus()
    if status == .notDetermined {
      SFSpeechRecognizer.requestAuthorization(checkMicrophone)
    } else {
      checkMicrophone(status)
    }
  }

  private func listen(_ locale: String?, _ millis: Int, _ reply: @escaping FlutterResult) {
    guard speechReply == nil, millis > 0, UIApplication.shared.applicationState == .active,
          microphoneGranted, SFSpeechRecognizer.authorizationStatus() == .authorized,
          let recognizer = recognizer(locale) else { reply(""); return }
    let id = UUID()
    turn = id
    speechReply = reply
    let audioSession = AVAudioSession.sharedInstance()
    do {
      try audioSession.setCategory(.record, mode: .measurement)
      try audioSession.setActive(true)
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.channelCount > 0, format.sampleRate > 0 else { finishSpeech(""); return }
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = false
      self.request = request
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
      tapInstalled = true
      task = recognizer.recognitionTask(with: request) { [weak self] result, error in
        DispatchQueue.main.async {
          guard let self, self.turn == id else { return }
          if let result, result.isFinal {
            self.finishSpeech(result.bestTranscription.formattedString)
          } else if error != nil {
            self.finishSpeech("")
          }
        }
      }
      engine.prepare()
      try engine.start()
      let cutoff = DispatchWorkItem { [weak self] in
        if self?.turn == id { self?.finishSpeech("") }
      }
      timeout = cutoff
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(min(millis, 10_000)), execute: cutoff)
    } catch {
      finishSpeech("")
    }
  }

  private func endRecording() {
    engine.stop()
    if tapInstalled {
      engine.inputNode.removeTap(onBus: 0)
      tapInstalled = false
    }
    request?.endAudio()
  }

  private func finishSpeech(_ text: String) {
    guard let reply = speechReply else { return }
    speechReply = nil
    turn = nil
    timeout?.cancel()
    timeout = nil
    endRecording()
    task?.cancel()
    task = nil
    request = nil
    try? AVAudioSession.sharedInstance().setActive(false)
    reply(String(text.prefix(500)))
  }

  private func speak(_ locale: String?, _ text: String?) -> Bool {
    guard let locale, locales.contains(locale) || locale == "en-GB", let text, !text.isEmpty, text.count <= 4000,
          let voice = AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language == locale }) else { return false }
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
    synthesizer.stopSpeaking(at: .immediate)
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    synthesizer.speak(utterance)
    return true
  }

  private func playWave(_ data: Data?, _ rate: Float, _ reply: @escaping FlutterResult) {
    finishPlayback(true)
    guard let data else { reply(false); return }
    playReply = reply
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
      let next = try AVAudioPlayer(data: data)
      player = next
      next.delegate = self
      if rate != 1 {
        next.enableRate = true
        next.rate = rate
      }
      if !next.play() { finishPlayback(false) }
    } catch {
      finishPlayback(false)
    }
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    if self.player === player { finishPlayback(flag) }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    if self.player === player { finishPlayback(false) }
  }

  private func finishPlayback(_ success: Bool) {
    let reply = playReply
    playReply = nil
    player?.stop()
    player = nil
    reply?(success)
  }

  @objc private func stopAll() {
    finishSpeech("")
    synthesizer.stopSpeaking(at: .immediate)
    finishPlayback(true)
  }
}
