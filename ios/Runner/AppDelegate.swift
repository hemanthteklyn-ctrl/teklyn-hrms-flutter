import GoogleMaps
import CoreLocation
import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let setupLocationManager = CLLocationManager()
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let key = Bundle.main.object(forInfoDictionaryKey: "OfficeMapsKey") as? String, !key.isEmpty, !key.hasPrefix("$") {
      GMSServices.provideAPIKey(key)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TeklynAttendanceCamera") {
      let channel = FlutterMethodChannel(
        name: "teklyn_hr/attendance_camera",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        guard call.method == "faceCount", let path = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let request = VNDetectFaceRectanglesRequest()
          let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
          do {
            try handler.perform([request])
            let count = request.results?.count ?? 0
            DispatchQueue.main.async { result(count) }
          } catch {
            DispatchQueue.main.async {
              result(FlutterError(code: "detection_failed", message: "Could not check the photo.", details: nil))
            }
          }
        }
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TeklynDeviceSetup") {
      let channel = FlutterMethodChannel(
        name: "teklyn_hr/device_setup",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { [weak self] call, result in
        if call.method == "mapsConfigured" {
          let key = Bundle.main.object(forInfoDictionaryKey: "OfficeMapsKey") as? String ?? ""
          result(!key.isEmpty && !key.hasPrefix("$"))
          return
        }
        guard call.method == "status", let self = self else {
          result(FlutterMethodNotImplemented)
          return
        }
        result([
          "preciseLocation": self.setupLocationManager.accuracyAuthorization == .fullAccuracy,
          "batteryReady": UIApplication.shared.backgroundRefreshStatus == .available
            && !ProcessInfo.processInfo.isLowPowerModeEnabled,
        ])
      }
    }
  }
}
