import Accelerate
import AVFoundation
import Flutter
import UIKit

/// On-device, zero-recording native iOS acoustic DSP plugin backing
/// `InstrumentAudio` (v2: 2048-sample FFT + V-curve EQ + split flux +
/// spectral flatness/centroid).
///
/// - `EventChannel("workout_app/instrument_audio")`: streams 11 normalized
///   floats at ~30 Hz:
///   `[rms, bass, mid, growl, air, bassFlux, trebleFlux, pitchNorm, clarity, flatness, centroid]`.
/// - `MethodChannel("workout_app/instrument_audio_control")`: handles
///   `checkPermission` and `requestPermission`.
///
/// Privacy & Bluetooth safety:
/// - Raw audio samples are analyzed strictly in memory and never stored or sent.
/// - `AVAudioSession` uses `.mixWithOthers` + `.allowBluetoothA2DP` and prefers
///   the built-in iPhone microphone so AirPods music playback stays in stereo.
final class InstrumentAudioPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  static let eventChannelName = "workout_app/instrument_audio"
  static let controlChannelName = "workout_app/instrument_audio_control"

  private static let fftSize = 2048
  private static let halfN = fftSize / 2
  private static let log2n = vDSP_Length(11) // 2^11 = 2048
  private static let minEmitIntervalSeconds: TimeInterval = 1.0 / 30.0

  private var audioEngine: AVAudioEngine?
  private var eventSink: FlutterEventSink?
  private var isStreaming = false
  private var isSessionActive = false
  private var needsSessionRestore = false
  private var lastEmitTime: TimeInterval = 0

  // Reusable Accelerate buffers (zero per-frame heap churn).
  private var fftSetup: FFTSetup?
  private var window = [Float](repeating: 0, count: fftSize)
  private var windowSqSum: Double = Double(fftSize)
  private var windowed = [Float](repeating: 0, count: fftSize)
  private var real = [Float](repeating: 0, count: halfN)
  private var imag = [Float](repeating: 0, count: halfN)
  private var magnitudes = [Float](repeating: 0, count: halfN)
  private var linearMags = [Float](repeating: 0, count: halfN)
  private var prevLinearMags = [Float](repeating: 0, count: halfN)
  private var adaptivePeakDb: Double = -32.0

  static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let instance = InstrumentAudioPlugin()

    let eventChannel = FlutterEventChannel(
      name: eventChannelName,
      binaryMessenger: messenger
    )
    eventChannel.setStreamHandler(instance)

    let controlChannel = FlutterMethodChannel(
      name: controlChannelName,
      binaryMessenger: messenger
    )
    registrar.addMethodCallDelegate(instance, channel: controlChannel)
  }

  override init() {
    super.init()
    fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
    vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_NORM))
    var sqSum: Float = 0
    vDSP_svesq(window, 1, &sqSum, vDSP_Length(Self.fftSize))
    windowSqSum = max(Double(sqSum), 1.0)
  }

  deinit {
    stopUpdates()
    if let setup = fftSetup {
      vDSP_destroy_fftsetup(setup)
    }
  }

  // MARK: - MethodChannel

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkPermission":
      result(currentPermissionStatus())
    case "requestPermission":
      AVAudioSession.sharedInstance().requestRecordPermission { granted in
        DispatchQueue.main.async {
          result(granted ? "granted" : "denied")
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func currentPermissionStatus() -> String {
    switch AVAudioSession.sharedInstance().recordPermission {
    case .granted:
      return "granted"
    case .denied:
      return "denied"
    case .undetermined:
      return "undetermined"
    @unknown default:
      return "undetermined"
    }
  }

  // MARK: - EventChannel

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    startUpdates()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stopUpdates()
    eventSink = nil
    return nil
  }

  private func startUpdates() {
    guard !isStreaming else { return }
    guard currentPermissionStatus() == "granted" else { return }

    do {
      let session = AVAudioSession.sharedInstance()
      needsSessionRestore = true
      try session.setCategory(
        .playAndRecord,
        mode: .measurement,
        options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP]
      )
      // On iOS 13+, .playAndRecord silences UIFeedbackGenerator and
      // CHHapticEngine unless recording haptics are explicitly opted in.
      if #available(iOS 13.0, *) {
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
      }
      if let builtInMic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
        try? session.setPreferredInput(builtInMic)
      }
      try session.setActive(true)
      isSessionActive = true

      let engine = AVAudioEngine()
      let inputNode = engine.inputNode
      let format = inputNode.outputFormat(forBus: 0)
      guard format.sampleRate > 0 else {
        stopUpdates()
        return
      }

      inputNode.removeTap(onBus: 0)
      inputNode.installTap(
        onBus: 0,
        bufferSize: AVAudioFrameCount(Self.fftSize),
        format: format
      ) { [weak self] buffer, _ in
        self?.processAudioBuffer(buffer, sampleRate: format.sampleRate)
      }

      engine.prepare()
      try engine.start()
      audioEngine = engine
      isStreaming = true
    } catch {
      stopUpdates()
    }
  }

  private func stopUpdates() {
    guard isStreaming || audioEngine != nil || isSessionActive || needsSessionRestore else {
      return
    }
    isStreaming = false
    if let engine = audioEngine {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
    audioEngine = nil
    lastEmitTime = 0
    adaptivePeakDb = -32.0
    for i in 0..<Self.halfN {
      prevLinearMags[i] = 0
    }

    let session = AVAudioSession.sharedInstance()
    if needsSessionRestore {
      try? session.setPreferredInput(nil)
    }
    if isSessionActive {
      isSessionActive = false
      // Release the recording session without interrupting AirPods A2DP music.
      try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
    if needsSessionRestore {
      needsSessionRestore = false
      // Restore non-recording .ambient (mixes with background music and keeps
      // standard system haptics enabled).
      try? session.setCategory(.ambient, mode: .default)
    }
  }

  // MARK: - On-Device vDSP Analysis (2048 FFT, Parseval V-Curve, AGC, Split Flux)

  private func processAudioBuffer(_ buffer: AVAudioPCMBuffer, sampleRate: Double) {
    let now = CACurrentMediaTime()
    if now - lastEmitTime < Self.minEmitIntervalSeconds { return }
    guard let channelData = buffer.floatChannelData?[0] else { return }
    let frameCount = Int(buffer.frameLength)
    guard frameCount >= Self.fftSize, let setup = fftSetup else { return }

    lastEmitTime = now

    // 1. True RMS amplitude in dBFS + adaptive peak ceiling for room/speaker volume.
    var rmsRaw: Float = 0
    vDSP_rmsqv(channelData, 1, &rmsRaw, vDSP_Length(Self.fftSize))
    let rmsDb = 20.0 * log10(max(Double(rmsRaw), 1e-6))

    // Absolute silence gate keeps dead-quiet mic thermal noise at 0.0.
    let silenceFloorDb = -66.0
    let activity = clamp01((rmsDb - silenceFloorDb) / 10.0)

    // Fast-attack, slow-decay ceiling (~8s @ 30 Hz) adapts smoothly from
    // quiet desktop speakers (~ -44 dBFS) up to loud club/gym speakers (~ -6 dBFS).
    if rmsDb > adaptivePeakDb {
      adaptivePeakDb += (min(rmsDb, -6.0) - adaptivePeakDb) * 0.25
    } else if rmsDb > silenceFloorDb {
      let target = min(-6.0, max(-44.0, rmsDb + 6.0))
      adaptivePeakDb += (target - adaptivePeakDb) * 0.004
    } else {
      adaptivePeakDb += (-38.0 - adaptivePeakDb) * 0.004
    }
    let ceilingDb = min(-6.0, max(-44.0, adaptivePeakDb))
    let spanDb = 34.0
    let floorDb = ceilingDb - spanDb
    let rms = clamp01((rmsDb - floorDb) / spanDb) * activity

    // 2. Hann window + 2048-point Real FFT.
    vDSP_vmul(channelData, 1, window, 1, &windowed, 1, vDSP_Length(Self.fftSize))

    real.withUnsafeMutableBufferPointer { rPtr in
      imag.withUnsafeMutableBufferPointer { iPtr in
        var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
        windowed.withUnsafeBufferPointer { wPtr in
          wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Self.halfN) { complexPtr in
            vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(Self.halfN))
          }
        }
        vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(Self.halfN))
      }
    }

    let binHz = sampleRate / Double(Self.fftSize)
    let parsevalNorm = sqrt(max(2.0 * Double(Self.fftSize) * windowSqSum, 1.0))

    // Parseval-normalized linear magnitudes + adaptive split spectral flux.
    let bassStart = max(1, Int(25.0 / binHz))
    let bassEnd = min(Self.halfN - 1, max(bassStart + 1, Int(160.0 / binHz)))
    let trebleStart = max(1, Int(2200.0 / binHz))
    let trebleEnd = min(Self.halfN - 1, max(trebleStart + 1, Int(12000.0 / binHz)))

    var bassFluxSum: Double = 0
    var trebleFluxSum: Double = 0
    var bassEnergySum: Double = 0
    var trebleEnergySum: Double = 0

    for i in 1..<Self.halfN {
      let normMag = sqrt(max(Double(magnitudes[i]), 0.0)) / parsevalNorm
      let prev = Double(prevLinearMags[i])
      if normMag > prev {
        let diff = normMag - prev
        if i >= bassStart && i <= bassEnd {
          bassFluxSum += diff
        } else if i >= trebleStart && i <= trebleEnd {
          trebleFluxSum += diff
        }
      }
      if i >= bassStart && i <= bassEnd {
        bassEnergySum += normMag
      } else if i >= trebleStart && i <= trebleEnd {
        trebleEnergySum += normMag
      }
      linearMags[i] = Float(normMag)
      prevLinearMags[i] = Float(normMag)
    }

    let peakLinRef = max(pow(10.0, ceilingDb / 20.0), 0.002)
    let bassFlux = clamp01((bassFluxSum / max(peakLinRef * 0.85, bassEnergySum * 0.35 + 1e-5))) * activity
    let trebleFlux = clamp01((trebleFluxSum / max(peakLinRef * 1.4, trebleEnergySum * 0.40 + 1e-5))) * activity

    // Parseval-invariant V-curve bands (no bin-count skew across SUB/MID/GROWL/AIR).
    let bass = bandEnergy(fromHz: 25.0, toHz: 140.0, binHz: binHz, floorDb: floorDb, spanDb: spanDb, gainOffsetDb: 4.0) * activity
    let mid = bandEnergy(fromHz: 200.0, toHz: 1600.0, binHz: binHz, floorDb: floorDb, spanDb: spanDb, gainOffsetDb: -6.0) * activity
    let growl = bandEnergy(fromHz: 2200.0, toHz: 6500.0, binHz: binHz, floorDb: floorDb, spanDb: spanDb, gainOffsetDb: 6.0) * activity
    let air = bandEnergy(fromHz: 6500.0, toHz: 12000.0, binHz: binHz, floorDb: floorDb, spanDb: spanDb, gainOffsetDb: 8.0) * activity

    // Noise-gated spectral flatness & centroid over 200-10000 Hz.
    let (flatness, centroid) = computeFlatnessAndCentroid(
      binHz: binHz,
      activity: activity,
      peakLinRef: peakLinRef
    )

    // 3. Time-domain autocorrelation for dominant pitch (60-1000 Hz) & clarity.
    let (pitchNorm, clarity) = estimatePitchAndClarity(channelData, sampleRate: sampleRate)

    let payload: [Double] = [
      rms,
      bass,
      mid,
      growl,
      air,
      bassFlux,
      trebleFlux,
      pitchNorm,
      clarity,
      flatness,
      centroid,
    ]
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }

  private func bandEnergy(
    fromHz: Double,
    toHz: Double,
    binHz: Double,
    floorDb: Double,
    spanDb: Double,
    gainOffsetDb: Double
  ) -> Double {
    let start = max(1, Int(fromHz / binHz))
    let end = min(Self.halfN - 1, max(start + 1, Int(toHz / binHz)))
    var powerSum: Double = 0
    for i in start...end {
      let m = Double(linearMags[i])
      powerSum += m * m
    }
    let bandRms = sqrt(powerSum)
    let db = 20.0 * log10(max(bandRms, 1e-6)) + gainOffsetDb
    return clamp01((db - floorDb) / spanDb)
  }

  private func computeFlatnessAndCentroid(
    binHz: Double,
    activity: Double,
    peakLinRef: Double
  ) -> (Double, Double) {
    guard activity > 0.02 else { return (0.0, 0.0) }

    // 1. Spectral centroid across 60-10000 Hz so sub-bass DnB pulls BRIGHT
    //    low (indigo/cobalt) while vocal growl & cymbals push BRIGHT high (amber/crimson).
    let centStart = max(1, Int(60.0 / binHz))
    let centEnd = min(Self.halfN - 1, max(centStart + 1, Int(10000.0 / binHz)))
    let binGate = max(peakLinRef * 0.015, 1e-5)
    var centMagSum: Double = 0
    var weightedFreqSum: Double = 0
    for i in centStart...centEnd {
      let m = Double(linearMags[i])
      if m < binGate { continue }
      centMagSum += m
      weightedFreqSum += (Double(i) * binHz) * m
    }
    let centroid: Double
    if centMagSum > 1e-7 {
      let rawCentroidHz = weightedFreqSum / centMagSum
      centroid = clamp01(
        (log2(max(rawCentroidHz, 60.0)) - log2(60.0)) / (log2(4500.0) - log2(60.0))
      ) * activity
    } else {
      centroid = 0.0
    }

    // 2. Spectral flatness across ALL bins in 200-10000 Hz (no dropped-bin bias),
    //    so tonal synths stay low while noisy distorted growl/guitars go high.
    let flatStart = max(1, Int(200.0 / binHz))
    let flatEnd = min(Self.halfN - 1, max(flatStart + 1, Int(10000.0 / binHz)))
    let totalBins = Double(flatEnd - flatStart + 1)
    let floorEps = 1e-7
    var logSum: Double = 0
    var magSum: Double = 0
    for i in flatStart...flatEnd {
      let m = Double(linearMags[i])
      logSum += log(m + floorEps)
      magSum += m
    }
    let geoMean = exp(logSum / totalBins)
    let arithMean = magSum / totalBins
    let rawFlatness = geoMean / (arithMean + floorEps)
    let flatness = clamp01((rawFlatness - 0.12) / 0.58) * activity
    return (flatness, centroid)
  }

  private func estimatePitchAndClarity(
    _ samples: UnsafePointer<Float>,
    sampleRate: Double
  ) -> (Double, Double) {
    // Decimate by 4 from 2048 samples (~512 effective samples @ ~12 kHz).
    let step = 4
    let effectiveRate = sampleRate / Double(step)
    let count = Self.fftSize / step
    let minLag = max(2, Int(effectiveRate / 1000.0))
    let maxLag = min(count / 2, Int(effectiveRate / 60.0))
    guard maxLag > minLag else { return (0.0, 0.0) }

    var energy0: Float = 0
    for i in 0..<count {
      let s = samples[i * step]
      energy0 += s * s
    }
    guard energy0 > 1e-5 else { return (0.0, 0.0) }

    var bestCorr: Float = 0
    var bestLag = minLag
    for lag in stride(from: minLag, through: maxLag, by: 2) {
      var dot: Float = 0
      var energyL: Float = 0
      let limit = count - lag
      for i in 0..<limit {
        let a = samples[i * step]
        let b = samples[(i + lag) * step]
        dot += a * b
        energyL += b * b
      }
      let denom = sqrt(max(energy0 * energyL, 1e-8))
      let norm = dot / denom
      if norm > bestCorr {
        bestCorr = norm
        bestLag = lag
      }
    }

    let clarity = clamp01(Double(bestCorr))
    let f0 = effectiveRate / Double(bestLag)
    let pitchNorm = clamp01((log2(max(f0, 60.0)) - log2(60.0)) / (log2(1000.0) - log2(60.0)))
    return (pitchNorm, clarity)
  }

  private func clamp01(_ value: Double) -> Double {
    if !value.isFinite { return 0.0 }
    return min(1.0, max(0.0, value))
  }
}
