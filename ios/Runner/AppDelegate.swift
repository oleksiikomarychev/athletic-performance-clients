import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let hapticsRegistrar = self.registrar(forPlugin: "InstrumentHapticsPlugin") {
      InstrumentHapticsPlugin.register(with: hapticsRegistrar)
    }
    if let motionRegistrar = self.registrar(forPlugin: "InstrumentMotionPlugin") {
      InstrumentMotionPlugin.register(with: motionRegistrar)
    }
    if let audioRegistrar = self.registrar(forPlugin: "InstrumentAudioPlugin") {
      InstrumentAudioPlugin.register(with: audioRegistrar)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

@objc class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    if let appDelegate = UIApplication.shared.delegate as? FlutterAppDelegate,
       let window = self.window {
      appDelegate.window = window
    }
  }
}
