import AVFoundation
import Flutter
import Network
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var downloadsPlugin: BackgroundDownloadPlugin?
  private var pendingBackgroundCompletion: (() -> Void)?
  private var secureSessionChannel: FlutterMethodChannel?
  private var storageChannel: FlutterMethodChannel?
  private var mobileUpdaterChannel: FlutterMethodChannel?
  private var networkChannel: FlutterMethodChannel?
  private var networkEvents: FlutterEventChannel?
  private var networkMonitorPlugin: NetworkMonitorPlugin?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let plugin = BackgroundDownloadPlugin(
      messenger: engineBridge.applicationRegistrar.messenger()
    )
    secureSessionChannel = FlutterMethodChannel(
      name: "bear_tv/secure_session",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    secureSessionChannel?.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(KeychainSession.read())
      case "write":
        let token = (call.arguments as? [String: Any])?["token"] as? String ?? ""
        do {
          try KeychainSession.write(token)
          result(nil)
        } catch {
          result(
            FlutterError(
              code: "keychain_write",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      case "delete":
        KeychainSession.delete()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    storageChannel = FlutterMethodChannel(
      name: "bear_tv/storage",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    storageChannel?.setMethodCallHandler { call, result in
      switch call.method {
      case "freeBytes":
        let path = (call.arguments as? [String: Any])?["path"] as? String ?? ""
        result(Self.freeBytes(path))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    mobileUpdaterChannel = FlutterMethodChannel(
      name: "bear_tv/mobile_updater",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    mobileUpdaterChannel?.setMethodCallHandler { call, result in
      switch call.method {
      case "getAppInfo":
        let info = Bundle.main.infoDictionary ?? [:]
        let versionName = info["CFBundleShortVersionString"] as? String ?? ""
        let versionCode = Int(info["CFBundleVersion"] as? String ?? "") ?? 0
        result([
          "versionName": versionName,
          "versionCode": versionCode,
          "supportedAbis": [],
        ])
      case "openReleasePage":
        let rawUrl =
          (call.arguments as? [String: Any])?["url"] as? String ?? ""
        guard
          let url = URL(string: rawUrl),
          let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http"
        else {
          result(
            FlutterError(
              code: "bad_url",
              message: "无效的更新地址",
              details: nil
            )
          )
          return
        }
        UIApplication.shared.open(url, options: [:]) { opened in
          if opened {
            result(nil)
          } else {
            result(
              FlutterError(
                code: "open_failed",
                message: "无法打开更新地址",
                details: nil
              )
            )
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let monitorPlugin = NetworkMonitorPlugin()
    networkMonitorPlugin = monitorPlugin
    networkChannel = FlutterMethodChannel(
      name: "bear_tv/network",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    networkChannel?.setMethodCallHandler { call, result in
      switch call.method {
      case "current":
        result(monitorPlugin.currentType)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    networkEvents = FlutterEventChannel(
      name: "bear_tv/network_events",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    networkEvents?.setStreamHandler(monitorPlugin)
    downloadsPlugin = plugin
    BackgroundDownloadPlugin.shared = plugin
    plugin.backgroundCompletion = pendingBackgroundCompletion
    pendingBackgroundCompletion = nil
  }

  private static func freeBytes(_ path: String) -> Int64? {
    guard !path.isEmpty else { return nil }
    do {
      let url = URL(fileURLWithPath: path)
      let values = try url.resourceValues(forKeys: [
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
      ])
      if let bytes = values.volumeAvailableCapacityForImportantUsage, bytes > 0 {
        return bytes
      }
      if let bytes = values.volumeAvailableCapacity, bytes > 0 {
        return Int64(bytes)
      }
      return nil
    } catch {
      return nil
    }
  }

  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if let plugin = BackgroundDownloadPlugin.shared {
      plugin.backgroundCompletion = completionHandler
    } else {
      pendingBackgroundCompletion = completionHandler
    }
  }
}

private final class NetworkMonitorPlugin: NSObject, FlutterStreamHandler {
  private let monitor = NWPathMonitor()
  private var sink: FlutterEventSink?

  override init() {
    super.init()
    monitor.pathUpdateHandler = { [weak self] path in
      DispatchQueue.main.async {
        self?.sink?(Self.type(of: path))
      }
    }
    monitor.start(queue: DispatchQueue(label: "com.levicy.bear.network-monitor"))
  }

  var currentType: String {
    Self.type(of: monitor.currentPath)
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = eventSink
    eventSink(currentType)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private static func type(of path: NWPath) -> String {
    guard path.status == .satisfied else { return "none" }
    if path.usesInterfaceType(.wifi) { return "wifi" }
    if path.usesInterfaceType(.cellular) { return "cellular" }
    if path.usesInterfaceType(.wiredEthernet) { return "ethernet" }
    return "other"
  }

  deinit {
    monitor.cancel()
  }
}

private enum KeychainSession {
  static let service = "com.levicy.bear.bearTvMobile"
  static let account = "bearer-session"

  static func read() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  static func write(_ token: String) throws {
    delete()
    let attributes: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
      kSecValueData as String: Data(token.utf8),
    ]
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  static func delete() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}

private final class BackgroundDownloadPlugin: NSObject, FlutterStreamHandler,
  URLSessionDownloadDelegate, AVAssetDownloadDelegate {
  static weak var shared: BackgroundDownloadPlugin?

  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  var backgroundCompletion: (() -> Void)?

  private lazy var directSession: URLSession = {
    let config = URLSessionConfiguration.background(
      withIdentifier: "com.levicy.bear.beartv.downloads"
    )
    config.sessionSendsLaunchEvents = true
    config.waitsForConnectivity = true
    return URLSession(configuration: config, delegate: self, delegateQueue: .main)
  }()

  private lazy var hlsSession: AVAssetDownloadURLSession = {
    let config = URLSessionConfiguration.background(
      withIdentifier: "com.levicy.bear.beartv.hls"
    )
    config.sessionSendsLaunchEvents = true
    config.waitsForConnectivity = true
    return AVAssetDownloadURLSession(
      configuration: config,
      assetDownloadDelegate: self,
      delegateQueue: .main
    )
  }()

  init(messenger: FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(
      name: "bear_tv/ios_downloads",
      binaryMessenger: messenger
    )
    events = FlutterEventChannel(
      name: "bear_tv/ios_download_events",
      binaryMessenger: messenger
    )
    super.init()
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    _ = directSession
    _ = hlsSession
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = eventSink
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? String ?? ""
    guard !id.isEmpty else {
      result(FlutterError(code: "bad_id", message: "missing task id", details: nil))
      return
    }
    switch call.method {
    case "start":
      if let pending = UserDefaults.standard.dictionary(
        forKey: "beartv.ios.pending.\(id)"
      ) {
        emit(pending)
        UserDefaults.standard.removeObject(forKey: "beartv.ios.pending.\(id)")
        result(true)
      } else {
        start(id: id, args: args, result: result)
      }
    case "pause":
      allTasks { tasks in
        tasks.first { $0.taskDescription == id }?.suspend()
        self.emit(["id": id, "status": "paused"])
        result(nil)
      }
    case "resume":
      allTasks { tasks in
        if let task = tasks.first(where: { $0.taskDescription == id }) {
          task.resume()
          result(nil)
        } else {
          self.start(id: id, args: args, result: result)
        }
      }
    case "remove":
      allTasks { tasks in
        for task in tasks where task.taskDescription == id {
          task.cancel()
        }
        if let directory = args["directory"] as? String {
          try? FileManager.default.removeItem(atPath: directory)
        }
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(
    id: String,
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    allTasks { tasks in
      if let task = tasks.first(where: { $0.taskDescription?.contains("\"id\":\"\(id)\"") == true }) {
        task.resume()
        result(true)
        return
      }
      self.startNew(id: id, args: args, result: result)
    }
  }

  private func startNew(
    id: String,
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    guard
      let urlString = args["url"] as? String,
      let url = URL(string: urlString),
      let directory = args["directory"] as? String
    else {
      result(FlutterError(code: "bad_args", message: "无效下载参数", details: nil))
      return
    }
    do {
      try FileManager.default.createDirectory(
        atPath: directory,
        withIntermediateDirectories: true
      )
    } catch {
      result(
        FlutterError(
          code: "storage",
          message: error.localizedDescription,
          details: nil
        )
      )
      return
    }

    let title = args["title"] as? String ?? "熊熊TV"
    let isHls = args["isHls"] as? Bool ?? false
    let description = encodeDescription([
      "id": id,
      "directory": directory,
      "isHls": isHls,
    ])
    let task: URLSessionTask
    if isHls {
      let headers = args["headers"] as? [String: String] ?? [:]
      let asset = AVURLAsset(
        url: url,
        options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
      )
      guard let hlsTask = hlsSession.makeAssetDownloadTask(
        asset: asset,
        assetTitle: title,
        assetArtworkData: nil,
        options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: 0]
      ) else {
        result(
          FlutterError(
            code: "unsupported_hls",
            message: "当前 HLS 资源无法创建后台下载任务",
            details: nil
          )
        )
        return
      }
      task = hlsTask
    } else {
      var request = URLRequest(url: url)
      for (key, value) in args["headers"] as? [String: String] ?? [:] {
        request.setValue(value, forHTTPHeaderField: key)
      }
      task = directSession.downloadTask(with: request)
    }
    task.taskDescription = description
    task.resume()
    result(true)
  }

  private func allTasks(_ completion: @escaping ([URLSessionTask]) -> Void) {
    let group = DispatchGroup()
    var output: [URLSessionTask] = []
    group.enter()
    directSession.getAllTasks { tasks in
      output.append(contentsOf: tasks)
      group.leave()
    }
    group.enter()
    hlsSession.getAllTasks { tasks in
      output.append(contentsOf: tasks)
      group.leave()
    }
    group.notify(queue: .main) {
      completion(output)
    }
  }

  private func decodeDescription(_ task: URLSessionTask) -> [String: Any]? {
    guard
      let raw = task.taskDescription,
      let data = raw.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data),
      let value = object as? [String: Any]
    else {
      return nil
    }
    return value
  }

  private func encodeDescription(_ value: [String: Any]) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: value) else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  private func emit(_ event: [String: Any]) {
    if let sink {
      sink(event)
      return
    }
    let status = event["status"] as? String
    if let id = event["id"] as? String,
       status == "completed" || status == "failed" {
      UserDefaults.standard.set(event, forKey: "beartv.ios.pending.\(id)")
    }
  }

  private func emitProgress(
    task: URLSessionTask,
    received: Int64,
    total: Int64,
    loadedMs: Int64 = 0,
    expectedMs: Int64 = 0
  ) {
    guard let id = decodeDescription(task)?["id"] as? String else {
      return
    }
    emit([
      "id": id,
      "status": "progress",
      "received": received,
      "total": total,
      "loadedMs": loadedMs,
      "expectedMs": expectedMs,
    ])
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    emitProgress(
      task: downloadTask,
      received: totalBytesWritten,
      total: totalBytesExpectedToWrite
    )
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard
      let metadata = decodeDescription(downloadTask),
      let id = metadata["id"] as? String,
      let directory = metadata["directory"] as? String
    else {
      return
    }
    let target = URL(fileURLWithPath: directory).appendingPathComponent("video.mp4")
    do {
      try? FileManager.default.removeItem(at: target)
      try FileManager.default.moveItem(at: location, to: target)
      emit([
        "id": id,
        "status": "completed",
        "relativePath": "video.mp4",
        "isHls": false,
        "bytes": fileSize(target.path),
      ])
    } catch {
      emit(["id": id, "status": "failed", "error": error.localizedDescription])
    }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: Error?
  ) {
    guard
      let error,
      let metadata = decodeDescription(task),
      let id = metadata["id"] as? String
    else {
      return
    }
    emit(["id": id, "status": "failed", "error": error.localizedDescription])
  }

  func urlSession(
    _ session: URLSession,
    assetDownloadTask: AVAssetDownloadTask,
    didLoad timeRange: CMTimeRange,
    totalTimeRangesLoaded loadedTimeRanges: [NSValue],
    timeRangeExpectedToLoad: CMTimeRange
  ) {
    let expected = timeRangeExpectedToLoad.duration.seconds
    let loaded = loadedTimeRanges.reduce(0.0) {
      $0 + $1.timeRangeValue.duration.seconds
    }
    let receivedBytes = assetDownloadTask.countOfBytesReceived
    let expectedBytes = assetDownloadTask.countOfBytesExpectedToReceive
    emitProgress(
      task: assetDownloadTask,
      received: receivedBytes > 0 ? receivedBytes : 0,
      total: expectedBytes > 0 ? expectedBytes : 0,
      loadedMs: Int64(loaded * 1000),
      expectedMs: Int64(expected * 1000)
    )
  }

  func urlSession(
    _ session: URLSession,
    assetDownloadTask: AVAssetDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard
      let metadata = decodeDescription(assetDownloadTask),
      let id = metadata["id"] as? String,
      let directory = metadata["directory"] as? String
    else {
      return
    }
    let target = URL(fileURLWithPath: directory)
      .appendingPathComponent("asset.movpkg")
    do {
      try? FileManager.default.removeItem(at: target)
      try FileManager.default.moveItem(at: location, to: target)
      emit([
        "id": id,
        "status": "completed",
        "relativePath": "asset.movpkg",
        "isHls": true,
        "bytes": fileSize(target.path),
      ])
    } catch {
      emit(["id": id, "status": "failed", "error": error.localizedDescription])
    }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    DispatchQueue.main.async {
      self.backgroundCompletion?()
      self.backgroundCompletion = nil
    }
  }

  private func fileSize(_ path: String) -> Int {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
      return 0
    }
    if !isDirectory.boolValue {
      let attrs = try? FileManager.default.attributesOfItem(atPath: path)
      return (attrs?[.size] as? NSNumber)?.intValue ?? 0
    }
    guard let enumerator = FileManager.default.enumerator(atPath: path) else {
      return 0
    }
    var total = 0
    for case let relative as String in enumerator {
      let full = URL(fileURLWithPath: path)
        .appendingPathComponent(relative)
        .path
      let attrs = try? FileManager.default.attributesOfItem(atPath: full)
      total += (attrs?[.size] as? NSNumber)?.intValue ?? 0
    }
    return total
  }
}
