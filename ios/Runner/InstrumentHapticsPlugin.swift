import AVFoundation
import CoreHaptics
import Flutter
import UIKit

/// Dual-tier native iOS haptic engine backing `InstrumentHaptics` over
/// `MethodChannel("com.workoutapp.instrument_haptics")`.
///
/// - Tier 1: Lazily cached & pre-warmed UIKit generators (`selection`,
///   `impact` across all 5 styles with scaled intensity, `notification`).
/// - Tier 2: `CHHapticEngine` procedural transient/continuous patterns and
///   bundled `.ahap` playback with automatic interruption recovery and
///   graceful Tier 1 fallback when hardware lacks Core Haptics.
final class InstrumentHapticsPlugin: NSObject, FlutterPlugin {
  static let channelName = "com.workoutapp.instrument_haptics"

  private let registrar: FlutterPluginRegistrar

  // Tier 1 UIKit generators (main-thread only).
  private var selectionGeneratorInstance: UISelectionFeedbackGenerator?
  private var notificationGeneratorInstance: UINotificationFeedbackGenerator?
  private var impactGenerators: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

  // Tier 2 Core Haptics state (main-thread only).
  private var engine: CHHapticEngine?
  private var engineNeedsStart = true
  private var activePlayers: [CHHapticPatternPlayer] = []
  private var scrollTexturePlayer: CHHapticAdvancedPatternPlayer?
  private var scrollTextureRunning = false
  private var scrollWatchdogWorkItem: DispatchWorkItem?

  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
    let center = NotificationCenter.default
    center.addObserver(
      self,
      selector: #selector(handleAudioSessionInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
    center.addObserver(
      self,
      selector: #selector(handleMediaServicesReset),
      name: AVAudioSession.mediaServicesWereResetNotification,
      object: nil
    )
  }

  deinit {
    scrollWatchdogWorkItem?.cancel()
    NotificationCenter.default.removeObserver(self)
  }

  @objc private func handleAudioSessionInterruption(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.engineNeedsStart = true
      self.activePlayers.removeAll()
      self.stopScrollTexture(clearPlayer: true)
    }
  }

  @objc private func handleMediaServicesReset() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      self.stopScrollTexture(clearPlayer: true)
      self.engine = nil
      self.engineNeedsStart = true
      self.activePlayers.removeAll()
      self.selectionGeneratorInstance = nil
      self.notificationGeneratorInstance = nil
      self.impactGenerators.removeAll()
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = InstrumentHapticsPlugin(registrar: registrar)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }
      self.dispatch(call, result: result)
    }
  }

  private func dispatch(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]

    switch call.method {
    case "supportsCoreHaptics":
      result(CHHapticEngine.capabilitiesForHardware().supportsHaptics)

    case "prepare":
      handlePrepare(args: args)
      result(nil)

    case "selection":
      let generator = getSelectionGenerator()
      generator.selectionChanged()
      generator.prepare()
      result(nil)

    case "impact":
      let styleName = args?["style"] as? String ?? "medium"
      let intensity = clampUnit(doubleValue(args?["intensity"]) ?? 1.0)
      triggerImpact(styleName: styleName, intensity: intensity)
      result(nil)

    case "notification":
      let typeName = args?["type"] as? String ?? "success"
      triggerNotification(typeName: typeName)
      result(nil)

    case "transient":
      let intensity = clampUnit(doubleValue(args?["intensity"]) ?? 0.7)
      let sharpness = clampUnit(doubleValue(args?["sharpness"]) ?? 0.5)
      let fallback = args?["fallback"] as? [String: Any]
      playTransient(intensity: intensity, sharpness: sharpness, fallback: fallback)
      result(nil)

    case "pattern":
      let rawEvents = args?["events"] as? [[String: Any]] ?? []
      let fallback = args?["fallback"] as? [String: Any]
      playPattern(rawEvents: rawEvents, fallback: fallback)
      result(nil)

    case "playAhap":
      let asset = args?["asset"] as? String ?? ""
      let intensityScale = clampUnit(doubleValue(args?["intensityScale"]) ?? 1.0)
      let fallback = args?["fallback"] as? [String: Any]
      playAhap(asset: asset, intensityScale: intensityScale, fallback: fallback)
      result(nil)

    case "startScrollTexture":
      let intensity = clampUnit(doubleValue(args?["intensity"]) ?? 0.0)
      let sharpness = clampUnit(doubleValue(args?["sharpness"]) ?? 0.85)
      startScrollTexture(intensity: intensity, sharpness: sharpness)
      result(nil)

    case "updateScrollTexture":
      let intensity = clampUnit(doubleValue(args?["intensity"]) ?? 0.0)
      let sharpness = clampUnit(doubleValue(args?["sharpness"]) ?? 0.85)
      updateScrollTexture(intensity: intensity, sharpness: sharpness)
      result(nil)

    case "stopScrollTexture":
      stopScrollTexture()
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Tier 1: UIKit Generators

  private func getSelectionGenerator() -> UISelectionFeedbackGenerator {
    if let cached = selectionGeneratorInstance {
      return cached
    }
    let generator = UISelectionFeedbackGenerator()
    generator.prepare()
    selectionGeneratorInstance = generator
    return generator
  }

  private func getNotificationGenerator() -> UINotificationFeedbackGenerator {
    if let cached = notificationGeneratorInstance {
      return cached
    }
    let generator = UINotificationFeedbackGenerator()
    generator.prepare()
    notificationGeneratorInstance = generator
    return generator
  }

  private func impactGenerator(for style: UIImpactFeedbackGenerator.FeedbackStyle) -> UIImpactFeedbackGenerator {
    if let cached = impactGenerators[style] {
      return cached
    }
    let generator = UIImpactFeedbackGenerator(style: style)
    generator.prepare()
    impactGenerators[style] = generator
    return generator
  }

  private func handlePrepare(args: [String: Any]?) {
    let type = args?["type"] as? String ?? "selection"
    switch type {
    case "selection":
      getSelectionGenerator().prepare()
    case "notification":
      getNotificationGenerator().prepare()
    case "impact":
      let style = parseImpactStyle(args?["style"] as? String ?? "medium")
      impactGenerator(for: style).prepare()
    case "engine":
      _ = ensureEngineStarted()
    default:
      break
    }
  }

  private func triggerImpact(styleName: String, intensity: Float) {
    guard intensity > 0.01 else { return }
    let style = parseImpactStyle(styleName)
    let generator = impactGenerator(for: style)
    generator.impactOccurred(intensity: CGFloat(intensity))
    generator.prepare()
  }

  private func triggerNotification(typeName: String) {
    let type = parseNotificationType(typeName)
    let generator = getNotificationGenerator()
    generator.notificationOccurred(type)
    generator.prepare()
  }

  private func playFallback(_ fallback: [String: Any]?) {
    guard let fallback = fallback else { return }
    let kind = fallback["kind"] as? String ?? ""
    switch kind {
    case "selection":
      let generator = getSelectionGenerator()
      generator.selectionChanged()
      generator.prepare()
    case "impact":
      let styleName = fallback["style"] as? String ?? "medium"
      let intensity = clampUnit(doubleValue(fallback["intensity"]) ?? 0.7)
      triggerImpact(styleName: styleName, intensity: intensity)
    case "notification":
      let typeName = fallback["type"] as? String ?? "success"
      triggerNotification(typeName: typeName)
    default:
      break
    }
  }

  private func parseImpactStyle(_ name: String) -> UIImpactFeedbackGenerator.FeedbackStyle {
    switch name {
    case "light":
      return .light
    case "medium":
      return .medium
    case "heavy":
      return .heavy
    case "soft":
      return .soft
    case "rigid":
      return .rigid
    default:
      return .medium
    }
  }

  private func parseNotificationType(_ name: String) -> UINotificationFeedbackGenerator.FeedbackType {
    switch name {
    case "success":
      return .success
    case "warning":
      return .warning
    case "error":
      return .error
    default:
      return .success
    }
  }

  // MARK: - Tier 2: Core Haptics Engine

  private func createEngine() -> CHHapticEngine? {
    do {
      let created = try CHHapticEngine()
      created.isAutoShutdownEnabled = true
      created.playsHapticsOnly = true
      created.isMutedForHaptics = false
      created.stoppedHandler = { [weak self, weak created] reason in
        DispatchQueue.main.async {
          guard let self = self, let created = created, self.engine === created else {
            return
          }
          self.engineNeedsStart = true
          self.activePlayers.removeAll()
          self.stopScrollTexture(clearPlayer: true)
          switch reason {
          case .engineDestroyed, .systemError:
            self.engine = nil
          default:
            break
          }
        }
      }
      created.resetHandler = { [weak self, weak created] in
        DispatchQueue.main.async {
          guard let self = self, let created = created, self.engine === created else {
            return
          }
          self.engineNeedsStart = true
          self.activePlayers.removeAll()
          self.stopScrollTexture(clearPlayer: true)
          // Rebuild on next haptic so we bind cleanly after an AVAudioSession
          // category switch or media server reset instead of staying wedged.
          self.engine = nil
        }
      }
      engine = created
      engineNeedsStart = true
      return created
    } catch {
      engine = nil
      engineNeedsStart = true
      return nil
    }
  }

  private func ensureEngineStarted() -> CHHapticEngine? {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
      return nil
    }

    if engine == nil {
      guard createEngine() != nil else { return nil }
    }

    guard let currentEngine = engine else { return nil }
    if !engineNeedsStart {
      return currentEngine
    }

    do {
      try currentEngine.start()
      engineNeedsStart = false
      return currentEngine
    } catch {
      // Recreate once in case the previous engine instance became invalidated
      // by an AVAudioSession category change (e.g. .playAndRecord) or reset.
      activePlayers.removeAll()
      stopScrollTexture(clearPlayer: true)
      engine = nil
      engineNeedsStart = true
      guard let rebuilt = createEngine() else { return nil }
      do {
        try rebuilt.start()
        engineNeedsStart = false
        return rebuilt
      } catch {
        engine = nil
        engineNeedsStart = true
        return nil
      }
    }
  }

  private func handlePlaybackError(_ error: Error, fallback: [String: Any]?) {
    engineNeedsStart = true
    activePlayers.removeAll()
    stopScrollTexture(clearPlayer: true)
    if let hapticError = error as? CHHapticError {
      switch hapticError.code {
      case .engineNotRunning, .serverInitFailed, .serverInterrupted, .invalidAudioSession, .unknownError:
        engine = nil
      default:
        break
      }
    } else {
      engine = nil
    }
    playFallback(fallback)
  }

  private func playTransient(
    intensity: Float,
    sharpness: Float,
    fallback: [String: Any]?
  ) {
    guard intensity > 0.01 else { return }
    guard let currentEngine = ensureEngineStarted() else {
      playFallback(fallback ?? ["kind": "impact", "style": sharpness > 0.6 ? "rigid" : "light", "intensity": intensity])
      return
    }

    let event = CHHapticEvent(
      eventType: .hapticTransient,
      parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
      ],
      relativeTime: 0
    )
    playCHHapticEvents([event], on: currentEngine, fallback: fallback)
  }

  private func playPattern(
    rawEvents: [[String: Any]],
    fallback: [String: Any]?
  ) {
    guard !rawEvents.isEmpty else { return }
    guard let currentEngine = ensureEngineStarted() else {
      playFallback(fallback)
      return
    }

    var events: [CHHapticEvent] = []
    events.reserveCapacity(rawEvents.count)
    for raw in rawEvents {
      let kind = raw["kind"] as? String ?? "transient"
      let time = max(0.0, doubleValue(raw["time"]) ?? 0.0)
      let intensity = clampUnit(doubleValue(raw["intensity"]) ?? 0.6)
      let sharpness = clampUnit(doubleValue(raw["sharpness"]) ?? 0.5)
      if intensity <= 0.01 { continue }

      let params = [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
      ]
      if kind == "continuous" {
        let duration = max(0.02, doubleValue(raw["duration"]) ?? 0.1)
        events.append(
          CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: params,
            relativeTime: time,
            duration: duration
          )
        )
      } else {
        events.append(
          CHHapticEvent(
            eventType: .hapticTransient,
            parameters: params,
            relativeTime: time
          )
        )
      }
    }

    guard !events.isEmpty else { return }
    playCHHapticEvents(events, on: currentEngine, fallback: fallback)
  }

  private func playCHHapticEvents(
    _ events: [CHHapticEvent],
    on currentEngine: CHHapticEngine,
    fallback: [String: Any]?
  ) {
    do {
      let pattern = try CHHapticPattern(events: events, parameters: [])
      let player = try currentEngine.makePlayer(with: pattern)
      prunePlayers()
      activePlayers.append(player)
      try player.start(atTime: CHHapticTimeImmediate)
    } catch {
      handlePlaybackError(error, fallback: fallback)
    }
  }

  private func playAhap(
    asset: String,
    intensityScale: Float,
    fallback: [String: Any]?
  ) {
    guard !asset.isEmpty, intensityScale > 0.01 else { return }
    guard let currentEngine = ensureEngineStarted() else {
      playFallback(fallback)
      return
    }

    let lookupKey = registrar.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: lookupKey, ofType: nil) else {
      playFallback(fallback)
      return
    }

    do {
      if abs(intensityScale - 1.0) < 0.01 {
        let url = URL(fileURLWithPath: path)
        try currentEngine.playPattern(from: url)
      } else {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let rawDict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
          playFallback(fallback)
          return
        }
        let patternDict = Dictionary(
          uniqueKeysWithValues: rawDict.map { (CHHapticPattern.Key(rawValue: $0.key), $0.value) }
        )
        let pattern = try CHHapticPattern(dictionary: patternDict)
        let player = try currentEngine.makePlayer(with: pattern)
        let scaleParam = CHHapticDynamicParameter(
          parameterID: .hapticIntensityControl,
          value: intensityScale,
          relativeTime: 0
        )
        try player.sendParameters([scaleParam], atTime: CHHapticTimeImmediate)
        prunePlayers()
        activePlayers.append(player)
        try player.start(atTime: CHHapticTimeImmediate)
      }
    } catch {
      handlePlaybackError(error, fallback: fallback)
    }
  }

  // MARK: - Continuous Scroll Glass Texture

  private static let scrollTextureBaseIntensity: Float = 0.25
  private static let scrollTextureBaseSharpness: Float = 0.90

  private func startScrollTexture(intensity: Float, sharpness: Float) {
    guard intensity > 0.008 else {
      stopScrollTexture()
      return
    }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
          let currentEngine = ensureEngineStarted() else {
      return
    }
    startScrollTexture(intensity: intensity, sharpness: sharpness, on: currentEngine)
  }

  private func startScrollTexture(
    intensity: Float,
    sharpness: Float,
    on currentEngine: CHHapticEngine
  ) {
    do {
      let player = try makeOrReuseScrollTexturePlayer(on: currentEngine)
      try sendScrollTextureParameters(
        on: player,
        intensity: intensity,
        sharpness: sharpness
      )
      if !scrollTextureRunning {
        try player.start(atTime: CHHapticTimeImmediate)
        scrollTextureRunning = true
      }
      scheduleScrollWatchdog()
    } catch {
      handleScrollTextureError(error)
    }
  }

  private func updateScrollTexture(intensity: Float, sharpness: Float) {
    guard intensity > 0.008 else {
      stopScrollTexture()
      return
    }
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
          let currentEngine = ensureEngineStarted() else {
      return
    }
    guard let player = scrollTexturePlayer, scrollTextureRunning else {
      startScrollTexture(intensity: intensity, sharpness: sharpness, on: currentEngine)
      return
    }

    do {
      try sendScrollTextureParameters(
        on: player,
        intensity: intensity,
        sharpness: sharpness
      )
      scheduleScrollWatchdog()
    } catch {
      handleScrollTextureError(error)
    }
  }

  private func stopScrollTexture(clearPlayer: Bool = false) {
    scrollWatchdogWorkItem?.cancel()
    scrollWatchdogWorkItem = nil

    if let player = scrollTexturePlayer, scrollTextureRunning {
      do {
        try player.stop(atTime: CHHapticTimeImmediate)
      } catch {
        // Stopping an already-stopped or invalidated player is safe to ignore.
      }
    }
    scrollTextureRunning = false
    if clearPlayer {
      scrollTexturePlayer = nil
    }
  }

  private func makeOrReuseScrollTexturePlayer(
    on currentEngine: CHHapticEngine
  ) throws -> CHHapticAdvancedPatternPlayer {
    if let existing = scrollTexturePlayer {
      return existing
    }
    let event = CHHapticEvent(
      eventType: .hapticContinuous,
      parameters: [
        CHHapticEventParameter(
          parameterID: .hapticIntensity,
          value: Self.scrollTextureBaseIntensity
        ),
        CHHapticEventParameter(
          parameterID: .hapticSharpness,
          value: Self.scrollTextureBaseSharpness
        ),
      ],
      relativeTime: 0,
      duration: 30.0
    )
    let pattern = try CHHapticPattern(events: [event], parameters: [])
    let player = try currentEngine.makeAdvancedPlayer(with: pattern)
    player.loopEnabled = true
    scrollTexturePlayer = player
    return player
  }

  private func sendScrollTextureParameters(
    on player: CHHapticAdvancedPatternPlayer,
    intensity: Float,
    sharpness: Float
  ) throws {
    let scaledIntensity = Double(intensity) / Double(Self.scrollTextureBaseIntensity)
    let intensityControl = clampUnit(scaledIntensity)
    let sharpnessOffset = Float(
      min(1.0, max(-1.0, Double(sharpness) - Double(Self.scrollTextureBaseSharpness)))
    )
    let params = [
      CHHapticDynamicParameter(
        parameterID: .hapticIntensityControl,
        value: intensityControl,
        relativeTime: 0
      ),
      CHHapticDynamicParameter(
        parameterID: .hapticSharpnessControl,
        value: sharpnessOffset,
        relativeTime: 0
      ),
    ]
    try player.sendParameters(params, atTime: CHHapticTimeImmediate)
  }

  private func scheduleScrollWatchdog() {
    scrollWatchdogWorkItem?.cancel()
    let item = DispatchWorkItem { [weak self] in
      self?.stopScrollTexture()
    }
    scrollWatchdogWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: item)
  }

  private func handleScrollTextureError(_ error: Error) {
    stopScrollTexture(clearPlayer: true)
    engineNeedsStart = true
    if let hapticError = error as? CHHapticError {
      switch hapticError.code {
      case .engineNotRunning, .serverInitFailed, .serverInterrupted, .invalidAudioSession, .unknownError:
        engine = nil
      default:
        break
      }
    } else {
      engine = nil
    }
  }

  /// Bounds retained pattern player references without interrupting active playback.
  private func prunePlayers() {
    if activePlayers.count >= 8 {
      activePlayers.removeFirst(activePlayers.count - 4)
    }
  }

  private func doubleValue(_ raw: Any?) -> Double? {
    if let d = raw as? Double { return d }
    if let n = raw as? NSNumber { return n.doubleValue }
    if let i = raw as? Int { return Double(i) }
    return nil
  }

  private func clampUnit(_ value: Double) -> Float {
    let clamped = min(1.0, max(0.0, value))
    return Float(clamped)
  }
}
