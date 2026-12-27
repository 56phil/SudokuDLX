import Foundation

/// How hard a puzzle is to crack, read off the number of search nodes the
/// dancing-links solver visits for its first solution. The cut-offs come from
/// measuring the bundled corpus (7,463 puzzles, solved once each):
///
/// | nodes | puzzles |
/// | --- | --- |
/// | ≤ 50 | 61 % |
/// | 51…400 | 34 % |
/// | > 400 | 5 % |
///
/// Node counts are a property of the solver, not of a person's reasoning, so
/// this is a proxy: it ranks the corpus sensibly but says nothing about how
/// long someone would take.
public enum Difficulty: Int, CaseIterable, Sendable, Codable, Comparable {
  case easy = 1
  case difficult = 2
  case veryDifficult = 3

  public static let easyLimit = 50
  public static let difficultLimit = 400

  public init(iterations: Int) {
    switch iterations {
    case ...Difficulty.easyLimit:
      self = .easy
    case ...Difficulty.difficultLimit:
      self = .difficult
    default:
      self = .veryDifficult
    }
  }

  public var title: String {
    switch self {
    case .easy: "Easy"
    case .difficult: "Difficult"
    case .veryDifficult: "Very difficult"
    }
  }

  /// The level's number, for the compact badge in the corpus list.
  public var level: Int { rawValue }

  public static func < (lhs: Difficulty, rhs: Difficulty) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

/// What the app knows about one puzzle: when it was last opened, when it was
/// last solved and how long that took.
public struct PuzzleRecord: Codable, Sendable, Equatable {
  public var lastLoaded: Date?
  public var lastSolved: Date?
  /// Time the last solve took — the engine's time when *Solve* did it, the
  /// person's time when they filled the grid in themselves.
  public var solveSeconds: TimeInterval?
  /// Search nodes of the last solve; the difficulty bucket comes from it.
  public var iterations: Int?

  public init(
    lastLoaded: Date? = nil,
    lastSolved: Date? = nil,
    solveSeconds: TimeInterval? = nil,
    iterations: Int? = nil
  ) {
    self.lastLoaded = lastLoaded
    self.lastSolved = lastSolved
    self.solveSeconds = solveSeconds
    self.iterations = iterations
  }

  public var difficulty: Difficulty? {
    iterations.map(Difficulty.init(iterations:))
  }
}
