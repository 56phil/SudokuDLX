import Foundation

/// The hand-solve clock: the seconds banked across pauses and relaunches, the
/// stretch that is running now, the final time of a grid finished by hand, and
/// the time hints and checks added to it.
struct HandSolveClock {
  /// What one hint or check costs the hand-solve clock.
  static let penalty: TimeInterval = 2

  /// The per-use cost as it reads on a button: `+2s`.
  static var penaltyText: String { "+\(Int(penalty))s" }

  /// Seconds the clock has banked across pauses and relaunches.
  var banked: TimeInterval = 0
  /// When the current running stretch began; nil while the clock is paused or
  /// the puzzle on screen is finished.
  var runningSince: Date?
  /// The final hand-solve time, once the grid was completed by hand.
  var finalSeconds: TimeInterval?
  /// How much of the clock so far came from hints and checks, in seconds. It
  /// rides along in the timer label so the help is visible after the fact.
  var helpPenalty: TimeInterval = 0

  /// How long the puzzle has been on screen, excluding paused stretches and
  /// the time the app spent closed. The view calls this from a `TimelineView`,
  /// which supplies the ticking date.
  func time(at date: Date) -> TimeInterval {
    let running = runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0
    return banked + running
  }

  /// Whether the clock is running. It stops when the grid is finished and
  /// while the app is in the background.
  var isRunning: Bool { runningSince != nil }

  /// Starts a stopped clock. A clock that is already running keeps the start
  /// of its current stretch.
  mutating func start(at date: Date) {
    guard runningSince == nil else { return }
    runningSince = date
  }

  /// Stops the clock and banks the time so far, so a night in the background
  /// does not count.
  mutating func bank(at date: Date) {
    banked = time(at: date)
    runningSince = nil
  }

  /// Banks the time so far, stops the clock and records that time as the
  /// final hand-solve time.
  mutating func finish(at date: Date) {
    bank(at: date)
    finalSeconds = banked
  }

  /// Charges a hint or check to the clock. The time joins the banked total, so
  /// it counts while the clock runs, survives a pause and a relaunch through
  /// the saved session, and is part of any undo snapshot taken afterwards.
  mutating func chargeHelp() {
    banked += Self.penalty
    helpPenalty += Self.penalty
  }

  /// Puts the clock where a loaded or restored puzzle left it: the elapsed
  /// time banked, no final time, the help taken so far, and running again on a
  /// puzzle that still needs work.
  mutating func reset(
    to elapsed: TimeInterval, penalty: TimeInterval, solved: Bool, at date: Date
  ) {
    banked = elapsed
    finalSeconds = nil
    helpPenalty = penalty
    runningSince = solved ? nil : date
  }

  /// An edit that takes a finished grid back to unfinished restarts the clock,
  /// keeping the banked time and withdrawing the recorded completion.
  mutating func resumeIfUnsolved(at date: Date) {
    guard !isRunning else { return }
    finalSeconds = nil
    start(at: date)
  }

  /// The clock label: the elapsed time, with the help taken so far appended
  /// once there is any, so a two-second charge is not just a jump in a digit.
  func label(at date: Date) -> String {
    let elapsed = Self.text(time(at: date))
    guard helpPenalty > 0 else { return elapsed }
    return "\(elapsed) · +\(Int(helpPenalty))s"
  }

  /// A span of seconds as `m:ss`.
  static func text(_ seconds: TimeInterval) -> String {
    let total = Int(seconds)
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}
