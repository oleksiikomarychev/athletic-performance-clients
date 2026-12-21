import CoreMotion
import Flutter
import UIKit

/// Magnetometer-free native iOS motion plugin backing `InstrumentParallax` over
/// `EventChannel("workout_app/instrument_motion")`.
///
/// Streams `[rollRad, pitchRad]` from `CMMotionManager.deviceMotion` using
/// `CMAttitudeReferenceFrame.xArbitraryZVertical` (gyro + accelerometer only,
/// zero magnetometer interference near ferromagnetic gym equipment).
final class InstrumentMotionPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  static let channelName = "workout_app/instrument_motion"

  private let motionManager = CMMotionManager()
  private let queue: OperationQueue = {
    let q = OperationQueue()
    q.name = "workout_app.instrument_motion"
    q.maxConcurrentOperationCount = 1
    q.qualityOfService = .userInteractive
    return q
  }()

  private var eventSink: FlutterEventSink?
  private var isStreaming = false

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterEventChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = InstrumentMotionPlugin()
    channel.setStreamHandler(instance)
  }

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
    guard motionManager.isDeviceMotionAvailable else { return }

    isStreaming = true
    motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
    motionManager.startDeviceMotionUpdates(
      using: .xArbitraryZVertical,
      to: queue
    ) { [weak self] motion, _ in
      guard let self = self, let motion = motion else { return }
      let roll = motion.attitude.roll
      let pitch = motion.attitude.pitch
      DispatchQueue.main.async { [weak self] in
        self?.eventSink?([roll, pitch])
      }
    }
  }

  private func stopUpdates() {
    guard isStreaming else { return }
    isStreaming = false
    motionManager.stopDeviceMotionUpdates()
  }

  deinit {
    stopUpdates()
  }
}
