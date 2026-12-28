import DLXCore
import Foundation

/// What a solve produced.
public struct SolveReport: Sendable {
  /// Solved grids in discovery order, at most `maxSolutions` of them.
  public let solutions: [Grid]
  /// Wall-clock time spent in the engine.
  public let elapsed: TimeInterval
  /// True when the search stopped at the time limit, so `solutions` is partial
  /// and an empty list does not prove there is no answer.
  public let timedOut: Bool
  /// True when the search stopped because its cancellation flag was set, so
  /// `solutions` is partial and the report should be discarded.
  public let cancelled: Bool
  /// True when the clues repeat a value in a row, column or box, so the grid
  /// was rejected without a search.
  public let contradictoryClues: Bool
  /// Search nodes the engine visited across the whole search.
  public let iterations: Int
  /// Search nodes visited when the first answer was recorded — the count the
  /// difficulty buckets are calibrated on. Zero when no answer was found.
  public let firstSolutionNodes: Int
  /// Why the engine returned no usable report, when it failed instead of
  /// answering. An empty `solutions` list only means "no solution" when this
  /// is nil, the search was not cancelled, and it did not time out.
  public let failure: Failure?

  /// A failure the caller must report as an error, not as "no solution".
  public enum Failure: Sendable, Equatable {
    /// The digits handed to the engine were not a puzzle.
    case malformedPuzzle
    /// The engine reported a status this build does not know.
    case engine
  }

  public var count: Int { solutions.count }
}

/// A flag any thread can set to stop a running solve at its next deadline
/// check (every 1,024 search nodes). The engine owns no reference to it, so it
/// must outlive the solve that uses it.
public final class SolveCancellation: @unchecked Sendable {
  private let flag: OpaquePointer?

  public init() {
    flag = dlx_cancel_create()
  }

  /// Asks the running solve to return; its report is then marked `cancelled`.
  public func cancel() {
    if let flag { dlx_cancel_set(flag) }
  }

  deinit {
    if let flag { dlx_cancel_destroy(flag) }
  }

  fileprivate var pointer: OpaquePointer? { flag }
}

/// The dancing-links engine the CLI project ships, behind a Swift interface.
public enum Solver {
  /// Solves `grid`, stopping after `maxSolutions` answers, `timeLimit` seconds,
  /// or when `cancellation` is set. A non-positive time limit means "no limit".
  public static func solve(
    _ grid: Grid,
    maxSolutions: Int = 2,
    timeLimit: TimeInterval = 2.5,
    cancellation: SolveCancellation? = nil
  ) -> SolveReport {
    let capacity = max(1, maxSolutions)
    var buffer = [UInt8](repeating: 0, count: capacity * Grid.cellCount)
    var written: Int32 = 0
    var timedOut: Int32 = 0
    var cancelled: Int32 = 0
    var iterations: UInt64 = 0
    var firstSolutionNodes: UInt64 = 0
    let milliseconds = timeLimit <= 0 ? 0 : Int32((timeLimit * 1000).rounded())

    let start = ContinuousClock.now
    let status = grid.digits.withCString { puzzle in
      buffer.withUnsafeMutableBufferPointer { out in
        dlx_solve_puzzle(
          puzzle, Int32(capacity), milliseconds, cancellation?.pointer, out.baseAddress,
          &written, &timedOut, &cancelled, &iterations, &firstSolutionNodes)
      }
    }
    let elapsed = start.duration(to: .now).timeInterval

    if status == DLX_ERR_CONTRADICTORY {
      return SolveReport(
        solutions: [], elapsed: elapsed, timedOut: false, cancelled: false,
        contradictoryClues: true, iterations: 0, firstSolutionNodes: 0, failure: nil)
    }
    guard status == DLX_OK else {
      return SolveReport(
        solutions: [], elapsed: elapsed, timedOut: false, cancelled: false,
        contradictoryClues: false, iterations: 0, firstSolutionNodes: 0,
        failure: status == DLX_ERR_MALFORMED ? .malformedPuzzle : .engine)
    }

    var solutions: [Grid] = []
    solutions.reserveCapacity(Int(written))
    for index in 0..<Int(written) {
      let offset = index * Grid.cellCount
      var solved = Grid()
      for cell in 0..<Grid.cellCount {
        solved[cell] = buffer[offset + cell] - 48
      }
      solutions.append(solved)
    }
    return SolveReport(
      solutions: solutions,
      elapsed: elapsed,
      timedOut: timedOut != 0,
      cancelled: cancelled != 0,
      contradictoryClues: false,
      iterations: Int(iterations),
      firstSolutionNodes: Int(firstSolutionNodes),
      failure: nil)
  }
}

extension Duration {
  /// The duration in seconds as a `TimeInterval`.
  public var timeInterval: TimeInterval {
    let parts = components
    return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
  }
}
