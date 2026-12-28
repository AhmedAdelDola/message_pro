import Foundation

// CXCall has no phone number. Its UUID is used in memory only, never as a CRM ID.
struct IOSCallObservation {
  let started: TimeInterval
  private(set) var candidate: UUID?
  private(set) var connected: TimeInterval?
  private(set) var ended: TimeInterval?
  private(set) var state = "waiting"
  private(set) var finished = false

  mutating func invalidate(_ reason: String) {
    state = reason
    finished = true
    connected = nil
    ended = nil
    candidate = nil
  }

  mutating func observe(id: UUID, outgoing: Bool, active: Bool, disconnected: Bool,
                        otherLiveCall: Bool, now: TimeInterval) {
    guard !finished else { return }
    guard outgoing, !otherLiveCall, candidate == nil || candidate == id else {
      invalidate("ambiguous")
      return
    }
    if candidate == nil {
      guard now >= started, now - started <= 20, !disconnected else {
        invalidate("incomplete")
        return
      }
      candidate = id
      state = "outgoing"
    }
    if disconnected {
      ended = now
      state = connected == nil ? "no_connection_observed" : "ended"
      finished = true
    } else if active && connected == nil {
      connected = now
      state = "connected"
    }
  }

  var elapsedSeconds: Int? {
    guard let start = connected, let end = ended, end >= start else { return nil }
    return Int(end - start)
  }
}
