import Darwin
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var systemEventHandler: ZephyrSystemEventHandler?
  private var quickPanelEventHandler: ZephyrQuickPanelEventHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let methodChannel = FlutterMethodChannel(
      name: "com.zephyr.app/device_info",
      binaryMessenger: messenger
    )
    methodChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "getDeviceInfo":
        result(ZephyrDeviceMetrics.deviceInfo())
      case "getMemoryAndThermal":
        result(ZephyrDeviceMetrics.memoryAndThermal())
      case "excludeFromBackup":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(
            FlutterError(
              code: "invalid_args",
              message: "Expected a non-empty file path.",
              details: nil
            )
          )
          return
        }
        do {
          try ZephyrDeviceMetrics.excludeFromBackup(path: path)
          result(true)
        } catch {
          result(
            FlutterError(
              code: "backup_flag_error",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let eventChannel = FlutterEventChannel(
      name: "com.zephyr.app/system_events",
      binaryMessenger: messenger
    )
    let handler = ZephyrSystemEventHandler()
    self.systemEventHandler = handler
    eventChannel.setStreamHandler(handler)

    let quickPanelChannel = FlutterEventChannel(
      name: "com.zephyr.app/quick_panel",
      binaryMessenger: messenger
    )
    let quickPanelHandler = ZephyrQuickPanelEventHandler()
    self.quickPanelEventHandler = quickPanelHandler
    quickPanelChannel.setStreamHandler(quickPanelHandler)
  }
}

private enum ZephyrDeviceMetrics {
  static func deviceInfo() -> [String: Any] {
    let processInfo = ProcessInfo.processInfo
    let device = UIDevice.current
    return [
      "physicalMemoryBytes": Int64(processInfo.physicalMemory),
      "osVersion": device.systemVersion,
      "deviceModel": hardwareModelIdentifier(),
      "availableDiskBytes": availableDiskBytes(),
      "memoryFootprintBytes": physFootprintBytes(),
      "availableMemoryBytes": availableProcessMemoryBytes(),
      "thermalState": thermalStateString(processInfo.thermalState),
    ]
  }

  static func memoryAndThermal() -> [String: Any] {
    let processInfo = ProcessInfo.processInfo
    return [
      "memoryFootprintBytes": physFootprintBytes(),
      "availableMemoryBytes": availableProcessMemoryBytes(),
      "thermalState": thermalStateString(processInfo.thermalState),
    ]
  }

  static func excludeFromBackup(path: String) throws {
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }

  private static func physFootprintBytes() -> Int64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
    let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    if kerr == KERN_SUCCESS {
      return Int64(info.phys_footprint)
    }
    return 0
  }

  private static func availableProcessMemoryBytes() -> Int64 {
    return Int64(os_proc_available_memory())
  }

  private static func availableDiskBytes() -> Int64 {
    let homeURL = URL(fileURLWithPath: NSHomeDirectory())
    do {
      let values = try homeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      if let capacity = values.volumeAvailableCapacityForImportantUsage {
        return capacity
      }
    } catch {
      // Fallback below.
    }
    do {
      let attrs = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
      if let free = attrs[.systemFreeSize] as? NSNumber {
        return free.int64Value
      }
    } catch {
      return 0
    }
    return 0
  }

  private static func hardwareModelIdentifier() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let mirror = Mirror(reflecting: systemInfo.machine)
    return mirror.children.reduce("") { identifier, element in
      guard let value = element.value as? Int8, value != 0 else { return identifier }
      return identifier + String(UnicodeScalar(UInt8(value)))
    }
  }

  static func thermalStateString(_ state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return "nominal"
    case .fair: return "fair"
    case .serious: return "serious"
    case .critical: return "critical"
    @unknown default: return "unknown"
    }
  }
}

private final class ZephyrSystemEventHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var observers: [NSObjectProtocol] = []

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    let center = NotificationCenter.default

    let memoryObserver = center.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.eventSink?("memoryWarning")
    }

    let thermalObserver = center.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      let state = ZephyrDeviceMetrics.thermalStateString(ProcessInfo.processInfo.thermalState)
      self?.eventSink?("thermalState:\(state)")
    }

    observers = [memoryObserver, thermalObserver]
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    let center = NotificationCenter.default
    for observer in observers {
      center.removeObserver(observer)
    }
    observers.removeAll()
    eventSink = nil
    return nil
  }
}

private final class ZephyrQuickPanelEventHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var observer: NSObjectProtocol?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events

    if UserDefaults.standard.bool(forKey: "zephyr_pending_quick_panel") {
      UserDefaults.standard.set(false, forKey: "zephyr_pending_quick_panel")
      DispatchQueue.main.async {
        events("openQuickPanel")
      }
    }

    observer = NotificationCenter.default.addObserver(
      forName: Notification.Name("ZephyrOpenQuickPanel"),
      object: nil,
      queue: .main
    ) { [weak self] _ in
      UserDefaults.standard.set(false, forKey: "zephyr_pending_quick_panel")
      self?.eventSink?("openQuickPanel")
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let observer = observer {
      NotificationCenter.default.removeObserver(observer)
    }
    observer = nil
    eventSink = nil
    return nil
  }
}
