import Flutter
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let connectivity = ConnectivityMonitor()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "karipa/connectivity", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "isOnline", let self = self else {
          return result(FlutterMethodNotImplemented)
        }
        self.connectivity.read(result)
      }
    FlutterEventChannel(name: "karipa/connectivity/events", binaryMessenger: messenger)
      .setStreamHandler(connectivity)
  }
}

private final class ConnectivityMonitor: NSObject, FlutterStreamHandler {
  private let monitor = NWPathMonitor()
  private var online: Bool?
  private var pending: [FlutterResult] = []
  private var sink: FlutterEventSink?

  override init() {
    super.init()
    monitor.pathUpdateHandler = { [weak self] path in
      DispatchQueue.main.async {
        guard let self = self else { return }
        let connected = path.status == .satisfied
        self.online = connected
        self.pending.forEach { $0(connected) }
        self.pending.removeAll()
        self.sink?(connected)
      }
    }
    monitor.start(queue: DispatchQueue(label: "karipa.connectivity"))
  }

  func read(_ result: @escaping FlutterResult) {
    if let online = online {
      result(online)
    } else {
      pending.append(result)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError? {
    sink = events
    if let online = online { events(online) }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}
