import ActivityKit
import AVFoundation
import Flutter
import MediaPlayer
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
  private var playbackChannel: FlutterMethodChannel?
  private var playbackTitle = "熊熊TV"
  private var playbackSubtitle = ""
  private var playbackPositionMs: Int64 = 0
  private var playbackDurationMs: Int64 = 0
  private var playbackIsPlaying = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let audioSession = AVAudioSession.sharedInstance()
    try? audioSession.setCategory(.playback, mode: .moviePlayback, options: [])
    configureRemoteCommands()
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
    playbackChannel = FlutterMethodChannel(
      name: "bear_tv/playback",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    playbackChannel?.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "deallocated", message: nil, details: nil))
        return
      }
      let arguments = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "prepare":
        playbackTitle = arguments["title"] as? String ?? "熊熊TV"
        playbackSubtitle = arguments["subtitle"] as? String ?? ""
        updateNowPlayingInfo()
        result(true)
      case "updateSession":
        playbackSubtitle =
          arguments["subtitle"] as? String ?? playbackSubtitle
        playbackIsPlaying = arguments["isPlaying"] as? Bool ?? false
        playbackPositionMs =
          (arguments["positionMs"] as? NSNumber)?.int64Value ?? 0
        playbackDurationMs =
          (arguments["durationMs"] as? NSNumber)?.int64Value ?? 0
        updateNowPlayingInfo()
        result(nil)
      case "enterPictureInPicture":
        result(false)
      case "stop":
        playbackIsPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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

  private func configureRemoteCommands() {
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.pauseCommand.isEnabled = true
    center.togglePlayPauseCommand.isEnabled = true
    center.nextTrackCommand.isEnabled = true
    center.previousTrackCommand.isEnabled = true

    center.playCommand.addTarget { [weak self] _ in
      self?.playbackChannel?.invokeMethod("onTogglePlayback", arguments: nil)
      return self == nil ? .commandFailed : .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      self?.playbackChannel?.invokeMethod("onTogglePlayback", arguments: nil)
      return self == nil ? .commandFailed : .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.playbackChannel?.invokeMethod("onTogglePlayback", arguments: nil)
      return self == nil ? .commandFailed : .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.playbackChannel?.invokeMethod("onNextEpisode", arguments: nil)
      return self == nil ? .commandFailed : .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.playbackChannel?.invokeMethod("onPreviousEpisode", arguments: nil)
      return self == nil ? .commandFailed : .success
    }
    UIApplication.shared.beginReceivingRemoteControlEvents()
  }

  private func updateNowPlayingInfo() {
    guard playbackIsPlaying || playbackPositionMs > 0 else {
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      return
    }
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: playbackTitle,
      MPMediaItemPropertyArtist:
        playbackSubtitle.isEmpty ? "熊熊TV" : playbackSubtitle,
      MPNowPlayingInfoPropertyElapsedPlaybackTime:
        Double(playbackPositionMs) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playbackIsPlaying ? 1.0 : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
    ]
    if playbackDurationMs > 0 {
      info[MPMediaItemPropertyPlaybackDuration] =
        Double(playbackDurationMs) / 1000
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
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

@available(iOS 16.2, *)
@MainActor
private final class DownloadLiveActivityTracker {
  static let shared = DownloadLiveActivityTracker()

  private struct Entry {
    var title: String
    var received: Int64
    var total: Int64
    var progress: Double
    var paused: Bool
  }

  private var activity: Activity<BearTvDownloadAttributes>?
  private var entries: [String: Entry] = [:]
  private var lastUpdate = Date.distantPast
  private var waitingForWifi = false

  private init() {
    activity = Activity<BearTvDownloadAttributes>.activities.first
  }

  func start(id: String, title: String) {
    if var entry = entries[id] {
      entry.title = title
      entry.paused = false
      entries[id] = entry
    } else {
      entries[id] = Entry(
        title: title,
        received: 0,
        total: 0,
        progress: 0,
        paused: false
      )
    }
    ensureActivity()
    scheduleUpdate(force: true)
  }

  func progress(id: String, received: Int64, total: Int64, fraction: Double? = nil) {
    guard var entry = entries[id], !entry.paused else { return }
    entry.received = max(0, received)
    entry.total = max(0, total)
    if let fraction, fraction > 0 {
      entry.progress = min(1, max(0, fraction))
    } else if total > 0 {
      entry.progress = min(1, max(0, Double(received) / Double(total)))
    }
    entries[id] = entry
    scheduleUpdate()
  }

  func finish(id: String) {
    entries.removeValue(forKey: id)
    scheduleUpdate(force: true, endWhenEmpty: true)
  }

  func pause(id: String) {
    guard var entry = entries[id] else { return }
    entry.paused = true
    entries[id] = entry
    scheduleUpdate(force: true, endWhenEmpty: true)
  }

  func setWaitingForWifi(_ waiting: Bool) {
    waitingForWifi = waiting
    if !entries.isEmpty {
      scheduleUpdate(force: true)
    }
  }

  private func ensureActivity() {
    guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let attributes = BearTvDownloadAttributes(startedAt: Date())
    let state = makeState()
    do {
      activity = try Activity.request(
        attributes: attributes,
        content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(60)),
        pushType: nil
      )
    } catch {
      print("[downloads] unable to start Live Activity: \(error)")
    }
  }

  private func scheduleUpdate(force: Bool = false, endWhenEmpty: Bool = false) {
    let now = Date()
    if !force, now.timeIntervalSince(lastUpdate) < 1.5 {
      return
    }
    lastUpdate = now
    let state = makeState()
    let currentActivity = activity
    let shouldEnd =
      endWhenEmpty &&
      (entries.isEmpty ||
        (!waitingForWifi && entries.values.allSatisfy(\.paused)))
    Task {
      if shouldEnd {
        await currentActivity?.end(nil, dismissalPolicy: .immediate)
        activity = nil
      } else if let currentActivity {
        await currentActivity.update(
          ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
        )
      } else {
        ensureActivity()
      }
    }
  }

  private func makeState() -> BearTvDownloadAttributes.ContentState {
    let activeEntries = entries.values.filter { !$0.paused }
    let waitingDisplay = waitingForWifi && !entries.isEmpty
    let title: String
    if activeEntries.count == 1, let only = activeEntries.first {
      title = only.title
    } else if activeEntries.isEmpty && waitingDisplay {
      title = "\(entries.count) 个下载任务"
    } else if activeEntries.isEmpty {
      title = "熊熊TV下载"
    } else {
      title = "\(activeEntries.count) 个下载任务"
    }
    let progress =
      activeEntries.isEmpty
      ? 0
      : activeEntries.reduce(0.0) { $0 + $1.progress } /
        Double(activeEntries.count)
    return BearTvDownloadAttributes.ContentState(
      progress: progress,
      activeCount: waitingDisplay ? entries.count : activeEntries.count,
      completedCount: entries.count - activeEntries.count,
      title: title,
      detail:
        waitingDisplay
            ? "等待WIFI后继续 · \(Int((progress * 100).rounded()))%"
        : activeEntries.isEmpty
            ? "下载已结束"
            : "正在下载 · \(Int((progress * 100).rounded()))%",
      state:
        waitingDisplay
            ? "waitingForWifi"
        : activeEntries.isEmpty
            ? "finished"
            : "downloading",
      updatedAt: Date()
    )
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
  private var pausedActivityIds = Set<String>()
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
    if call.method == "updateLiveActivity" {
      if #available(iOS 16.2, *) {
        let waiting = args["waiting"] as? Bool ?? false
        Task { @MainActor in
          DownloadLiveActivityTracker.shared.setWaitingForWifi(waiting)
        }
      }
      result(nil)
      return
    }
    let id = args["id"] as? String ?? ""
    guard !id.isEmpty else {
      result(FlutterError(code: "bad_id", message: "missing task id", details: nil))
      return
    }
    switch call.method {
    case "start":
      pausedActivityIds.remove(id)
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
      pausedActivityIds.insert(id)
      allTasks { tasks in
        tasks.first { self.taskId(of: $0) == id }?.suspend()
        self.emit(["id": id, "status": "paused"])
        result(nil)
      }
    case "resume":
      allTasks { tasks in
        if let task = tasks.first(where: { self.taskId(of: $0) == id }) {
          task.resume()
          result(nil)
        } else {
          self.start(id: id, args: args, result: result)
        }
      }
    case "remove":
      pausedActivityIds.remove(id)
      allTasks { tasks in
        for task in tasks where self.taskId(of: task) == id {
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
      if let task = tasks.first(where: { self.taskId(of: $0) == id }) {
        if #available(iOS 16.2, *) {
          let title = args["title"] as? String ?? "熊熊TV"
          Task { @MainActor in
            DownloadLiveActivityTracker.shared.start(id: id, title: title)
          }
        }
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
      if #available(iOS 16.2, *) {
      Task { @MainActor in
        DownloadLiveActivityTracker.shared.start(id: id, title: title)
      }
    }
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

  private func taskId(of task: URLSessionTask) -> String? {
    decodeDescription(task)?["id"] as? String
  }

  private func encodeDescription(_ value: [String: Any]) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: value) else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  private func emit(_ event: [String: Any]) {
    if #available(iOS 16.2, *), let id = event["id"] as? String {
      let status = event["status"] as? String ?? ""
      if status == "completed" || status == "failed" {
        pausedActivityIds.remove(id)
        Task { @MainActor in
          DownloadLiveActivityTracker.shared.finish(id: id)
        }
      } else if status == "paused" {
        Task { @MainActor in
          DownloadLiveActivityTracker.shared.pause(id: id)
        }
      }
    }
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
    if #available(iOS 16.2, *), !pausedActivityIds.contains(id) {
      Task { @MainActor in
        DownloadLiveActivityTracker.shared.progress(
          id: id,
          received: received,
          total: total,
          fraction:
            expectedMs > 0 && loadedMs > 0
            ? Double(loadedMs) / Double(expectedMs)
            : nil
        )
      }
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
