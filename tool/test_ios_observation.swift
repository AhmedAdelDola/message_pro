import Foundation
@main
struct ObservationChecks {
  static func main() {
    let a = UUID()
    var test = IOSCallObservation(started: 0)
    func observe(_ time: Double, active: Bool = false, ended: Bool = false) {
      test.observe(id: a, outgoing: true, active: active, disconnected: ended, otherLiveCall: false, now: time)
    }
    observe(1)
    observe(9, active: true)
    observe(12, active: true)
    observe(39, active: true, ended: true)
    precondition(test.elapsedSeconds == 30 && test.state == "ended")
    test = IOSCallObservation(started: 0)
    observe(1)
    observe(15, active: true, ended: true)
    precondition(test.elapsedSeconds == nil && test.state == "no_connection_observed")
    test = IOSCallObservation(started: 0)
    observe(1)
    observe(3, active: true)
    test.observe(id: UUID(), outgoing: false, active: true, disconnected: false, otherLiveCall: true, now: 4)
    precondition(test.state == "ambiguous" && test.connected == nil && test.elapsedSeconds == nil)
    test = IOSCallObservation(started: 0)
    observe(22)
    precondition(test.state == "incomplete" && test.candidate == nil)
    test = IOSCallObservation(started: 0)
    observe(1)
    test.observe(id: UUID(), outgoing: true, active: false, disconnected: false, otherLiveCall: false, now: 2)
    precondition(test.state == "ambiguous")
    print("All 5 iOS observation checks passed")
  }
}
