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
  /// True when the clues repeat a value in a row, column or box, so the grid
  /// was rejected without a search.
  public let contradictoryClues: Bool
  /// Search nodes the engine visited; the corpus difficulty buckets use it.
  public let iterations: Int

  public var count: Int { solutions.count }
}

/// The dancing-links engine the CLI project ships, behind a Swift interface.
public enum Solver {
  /// Solves `grid`, stopping after `maxSolutions` answers or `timeLimit`
  /// seconds. A non-positive time limit means "no limit".
  public static func solve(
    _ grid: Grid,
    maxSolutions: Int = 2,
    timeLimit: TimeInterval = 2.5
  ) -> SolveReport {
    let capacity = max(1, maxSolutions)
    var buffer = [UInt8](repeating: 0, count: capacity * Grid.cellCount)
    var written: Int32 = 0
    var timedOut: Int32 = 0
    var iterations: UInt64 = 0
    let milliseconds = timeLimit <= 0 ? 0 : Int32((timeLimit * 1000).rounded())

    let start = ContinuousClock.now
    let status = grid.digits.withCString { puzzle in
      buffer.withUnsafeMutableBufferPointer { out in
        dlx_solve_puzzle(
          puzzle, Int32(capacity), milliseconds, out.baseAddress, &written, &timedOut,
          &iterations)
      }
    }
    let elapsed = start.duration(to: .now).timeInterval

    if status == DLX_ERR_CONTRADICTORY {
      return SolveReport(
        solutions: [], elapsed: elapsed, timedOut: false, contradictoryClues: true,
        iterations: 0)
    }
    guard status == DLX_OK else {
      return SolveReport(
        solutions: [], elapsed: elapsed, timedOut: false, contradictoryClues: false,
        iterations: 0)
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
      contradictoryClues: false,
      iterations: Int(iterations))
  }
}

extension Duration {
  /// The duration in seconds as a `TimeInterval`.
  public var timeInterval: TimeInterval {
    let parts = components
    return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
  }
}
