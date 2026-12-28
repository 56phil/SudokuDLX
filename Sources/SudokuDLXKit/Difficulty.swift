import Foundation

/// How hard a puzzle is to crack, read off the number of search nodes the
/// dancing-links solver visits for its first solution. The cut-offs come from
/// measuring the bundled corpus (7,463 puzzles, solved once each) and are the
/// quantiles of a normal distribution split into five bins: the extremes stay
/// near 512 puzzles and the middle carries the mass.
///
/// | nodes | puzzles |
/// | --- | --- |
/// | ≤ 35 | 8 % |
/// | 36…43 | 24 % |
/// | 44…55 | 37 % |
/// | 56…300 | 23 % |
/// | > 300 | 7 % |
///
/// Node counts are a property of the solver, not of a person's reasoning, so
/// this is a proxy: it ranks the corpus sensibly but says nothing about how
/// long someone would take. The bucket is recomputed from the node count on
/// every read, so changing a cut-off re-labels existing history without a
/// migration.
public enum Difficulty: Int, CaseIterable, Sendable, Codable, Comparable {
  case veryEasy = 1
  case easy = 2
  case medium = 3
  case difficult = 4
  case veryDifficult = 5

  public static let veryEasyLimit = 35
  public static let easyLimit = 43
  public static let mediumLimit = 55
  public static let difficultLimit = 300

  public init(iterations: Int) {
    switch iterations {
    case ...Difficulty.veryEasyLimit:
      self = .veryEasy
    case ...Difficulty.easyLimit:
      self = .easy
    case ...Difficulty.mediumLimit:
      self = .medium
    case ...Difficulty.difficultLimit:
      self = .difficult
    default:
      self = .veryDifficult
    }
  }

  public var title: String {
    switch self {
    case .veryEasy: "Very easy"
    case .easy: "Easy"
    case .medium: "Medium"
    case .difficult: "Difficult"
    case .veryDifficult: "Very difficult"
    }
  }

  public static func < (lhs: Difficulty, rhs: Difficulty) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

/// What the app knows about one puzzle: when it was last opened, when it was
/// last solved and how long the person took.
public struct PuzzleRecord: Codable, Sendable, Equatable {
  public var lastLoaded: Date?
  public var lastSolved: Date?
  /// The person's best time for this puzzle — the hand-solve clock, never the
  /// engine's. This is the number the corpus shows as *best* and sorts by.
  public var solveSeconds: TimeInterval?
  /// Wall-clock time the engine spent when *Solve* produced the answer. Kept
  /// apart from `solveSeconds` so a millisecond search cannot become a best
  /// time no one can beat.
  public var engineSeconds: TimeInterval?
  /// Search nodes of the last solve; the difficulty bucket comes from it.
  public var iterations: Int?

  public init(
    lastLoaded: Date? = nil,
    lastSolved: Date? = nil,
    solveSeconds: TimeInterval? = nil,
    engineSeconds: TimeInterval? = nil,
    iterations: Int? = nil
  ) {
    self.lastLoaded = lastLoaded
    self.lastSolved = lastSolved
    self.solveSeconds = solveSeconds
    self.engineSeconds = engineSeconds
    self.iterations = iterations
  }

  public var difficulty: Difficulty? {
    iterations.map(Difficulty.init(iterations:))
  }
}
