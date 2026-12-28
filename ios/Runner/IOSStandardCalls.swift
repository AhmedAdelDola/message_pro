import Foundation
import Flutter
import UIKit
import CallKit

/// Main queue only. Persist a work request before opening Phone. CallKit
/// observations are local diagnostics and are never included in pending().
final class IOSStandardCalls: NSObject, CXCallObserverDelegate {
  private typealias Row = [String: Any]
  private let observer = CXCallObserver()
  private var current: String?
  private var sample: IOSCallObservation?
  private var live: [String: Row] = [:]
  private let clock = ISO8601DateFormatter()

  func register(_ messenger: FlutterBinaryMessenger) {
    clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let channel = FlutterMethodChannel(name: "message_pro/ios_standard", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, let args = call.arguments as? Row,
            let owner = args["owner"] as? String, !owner.isEmpty else {
        result(FlutterError(code: "invalid_owner", message: nil, details: nil))
        return
      }
      do {
        try self.handle(call.method, owner: owner, args: args, result: result)
      } catch {
        result(FlutterError(code: "local_storage", message: nil, details: nil))
      }
    }
    NotificationCenter.default.addObserver(self, selector: #selector(resumed),
      name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  private func directory() throws -> URL {
    var url = try FileManager.default.url(for: .applicationSupportDirectory,
      in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("IOSWorkAttempts", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
    return url
  }

  private func save(_ row: Row, _ id: String) throws {
    let data = try JSONSerialization.data(withJSONObject: row)
    try data.write(to: directory().appendingPathComponent(id),
                   options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    if id == current { live[id] = row }
  }

  private func rows(_ owner: String) throws -> [Row] {
    var rows: [Row] = []
    for url in try FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: nil) {
      let id = url.lastPathComponent
      guard UUID(uuidString: id) != nil,
            var row = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Row,
            row["owner"] as? String == owner else { continue }
      if id != current && row["closed"] as? Bool != true {
        // Interrupted by termination. Never re-open tel: or attach a later call.
        if row["handoff"] == nil { setEvent(&row, "unknown") }
        row["state"] = "interrupted"
        row["closed"] = true
        try save(row, id)
      }
      rows.append(row)
    }
    let sorted = rows.sorted { ($0["time"] as? String ?? "") > ($1["time"] as? String ?? "") }
    for row in sorted.dropFirst(30) where row["synced"] as? Bool == true {
      if let id = row["id"] as? String, id != current, UUID(uuidString: id) != nil {
        try? FileManager.default.removeItem(at: directory().appendingPathComponent(id))
      }
    }
    return sorted
  }

  private func setEvent(_ row: inout Row, _ outcome: String) {
    guard row["events"] == nil else { return }
    row["handoff"] = outcome
    row["events"] = [["kind": "ios_handoff_result", "seq": 1,
      "event_id": UUID().uuidString.lowercased(), "at": clock.string(from: Date()),
      "result": outcome] as Row]
  }

  private func handle(_ method: String, owner: String, args: Row, result: @escaping FlutterResult) throws {
    switch method {
    case "start":
      guard current == nil, !observer.calls.contains(where: { !$0.hasEnded }) else {
        result(FlutterError(code: "busy", message: nil, details: nil))
        return
      }
      guard let body = args["body"] as? Row, let id = body["client_call_id"] as? String,
            UUID(uuidString: id) != nil, let phone = body["to_number"] as? String,
            phone.range(of: #"^\+[1-9][0-9]{1,14}$"#, options: .regularExpression) != nil,
            let url = URL(string: "tel:" + phone),
            !FileManager.default.fileExists(atPath: try directory().appendingPathComponent(id).path)
      else { result(false); return }
      let row: Row = ["owner":owner, "id":id, "body":body, "state":"waiting",
                      "time":clock.string(from: Date()), "suffix":String(phone.suffix(4))]
      try save(row, id)
      current = id
      live[id] = row
      sample = IOSCallObservation(started: ProcessInfo.processInfo.systemUptime)
      observer.setDelegate(self, queue: .main)
      UIApplication.shared.open(url, options: [:]) { [weak self] ok in
        guard let self = self, self.current == id, var row = self.live[id] else {
          result(false); return
        }
        self.setEvent(&row, ok ? "accepted" : "not_opened")
        self.live[id] = row
        if !ok { self.sample?.invalidate("not_opened") }
        self.persistSample()
        result(ok)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 21) { [weak self] in
        guard let self = self, self.current == id, self.sample?.candidate == nil else { return }
        self.stop("incomplete")
      }
    case "pending", "diagnostics":
      let all = try rows(owner)
      if method == "pending" {
        result(all.reversed().compactMap { row -> Row? in
          guard row["blocked"] == nil, let body = row["body"], let events = row["events"] else { return nil }
          var item: Row = ["body":body, "events":events, "done":true]
          item["sent"] = row["sent"]
          item["server"] = row["server"]
          return item
        })
      } else {
        let fields = ["id","time","suffix","handoff","state","seconds","connectedAt","endedAt","blocked","synced"]
        result(all.prefix(30).map { row in row.filter { fields.contains($0.key) } })
      }
    case "mark":
      guard let id = args["id"] as? String,
            var row = try rows(owner).first(where: { $0["id"] as? String == id }) else {
        result(false); return
      }
      switch args["action"] as? String {
      case "sent": row["sent"] = true
      case "saved": row["server"] = args["server"]
      case "block": row["blocked"] = true
      case "ack":
        row["synced"] = true
        row.removeValue(forKey: "body")
        row.removeValue(forKey: "events")
      default: result(false); return
      }
      try save(row, id)
      result(true)
    case "clearDiagnostics":
      for row in try rows(owner) {
        guard let id = row["id"] as? String, id != current else { continue }
        if row["synced"] as? Bool == true {
          try FileManager.default.removeItem(at: directory().appendingPathComponent(id))
        } else {
          var clean = row
          for key in ["seconds","connectedAt","endedAt","suffix"] { clean.removeValue(forKey:key) }
          clean["state"] = "cleared"
          try save(clean,id)
        }
      }
      result(true)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func stop(_ reason: String) {
    sample?.invalidate(reason)
    if let id = current, var row = live[id], row["handoff"] == nil {
      setEvent(&row, "unknown")
      live[id] = row
    }
    persistSample()
  }

  private func persistSample() {
    guard let id = current, var row = live[id], let sample = sample else { return }
    row["state"] = sample.state
    if sample.connected == nil { row.removeValue(forKey:"connectedAt") }
    else if row["connectedAt"] == nil { row["connectedAt"] = clock.string(from: Date()) }
    if sample.ended != nil && row["endedAt"] == nil { row["endedAt"] = clock.string(from: Date()) }
    row["seconds"] = sample.elapsedSeconds
    let done = sample.finished && row["handoff"] != nil
    row["closed"] = done
    live[id] = row
    try? save(row,id)
    if done {
      observer.setDelegate(nil, queue: nil)
      live.removeValue(forKey:id)
      current = nil
      self.sample = nil
    }
  }

  @objc private func resumed() {
    guard let id = current else { return }
    DispatchQueue.main.asyncAfter(deadline: .now()+1.5) { [weak self] in
      guard let self = self, self.current == id, let sample = self.sample else { return }
      if !self.observer.calls.contains(where: { $0.uuid == sample.candidate && !$0.hasEnded }) {
        self.stop("incomplete")
      }
    }
  }

  func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
    guard current != nil else { return }
    let other = callObserver.calls.contains { $0.uuid != call.uuid && !$0.hasEnded }
    sample?.observe(id: call.uuid, outgoing: call.isOutgoing, active: call.hasConnected,
                    disconnected: call.hasEnded, otherLiveCall: other,
                    now: ProcessInfo.processInfo.systemUptime)
    persistSample()
  }
}
