import Foundation

/// How the corpus list is ordered.
public enum CorpusSort: String, CaseIterable, Identifiable, Sendable {
  /// The order the puzzles appear in the file.
  case corpus
  case difficulty
  case recentlyOpened
  case recentlySolved
  case fastestSolved

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .corpus: "Corpus order"
    case .difficulty: "Difficulty"
    case .recentlyOpened: "Recently opened"
    case .recentlySolved: "Recently solved"
    case .fastestSolved: "Fastest solved"
    }
  }
}

extension Corpus {
  /// The puzzles matching `query`, in the chosen order.
  ///
  /// Difficulty and the timestamps come from the history, and difficulty may
  /// also come from a node count the browser computed for a puzzle nobody has
  /// played — `iterations` is keyed by position in the corpus. Puzzles with
  /// nothing recorded sort last and keep the file order among themselves.
  public func indices(
    matching query: String,
    sortedBy sort: CorpusSort,
    history: CorpusHistory?,
    iterations: [Int: Int] = [:],
    reversed: Bool = false
  ) -> [Int] {
    let ordered = ordering(
      matching: query, sortedBy: sort, history: history, iterations: iterations)
    return reversed ? ordered.reversed() : ordered
  }

  private func ordering(
    matching query: String,
    sortedBy sort: CorpusSort,
    history: CorpusHistory?,
    iterations: [Int: Int]
  ) -> [Int] {
    let matched = indices(matching: query)
    switch sort {
    case .corpus:
      return matched
    case .difficulty:
      return matched.sorted { lhs, rhs in
        switch (difficulty(at: lhs, history, iterations), difficulty(at: rhs, history, iterations))
        {
        case (let left?, let right?):
          return left == right ? lhs < rhs : left < right
        case (nil, _?):
          return false
        case (_?, nil):
          return true
        case (nil, nil):
          return lhs < rhs
        }
      }
    case .recentlyOpened:
      return matched.sorted { lhs, rhs in
        order(
          record(at: lhs, history)?.lastLoaded, record(at: rhs, history)?.lastLoaded, lhs, rhs,
          newestFirst: true)
      }
    case .recentlySolved:
      return matched.sorted { lhs, rhs in
        order(
          record(at: lhs, history)?.lastSolved, record(at: rhs, history)?.lastSolved, lhs, rhs,
          newestFirst: true)
      }
    case .fastestSolved:
      return matched.sorted { lhs, rhs in
        order(
          record(at: lhs, history)?.solveSeconds, record(at: rhs, history)?.solveSeconds, lhs, rhs,
          newestFirst: false)
      }
    }
  }

  private func record(at index: Int, _ history: CorpusHistory?) -> PuzzleRecord? {
    history?.record(for: puzzles[index].digits)
  }

  private func difficulty(
    at index: Int, _ history: CorpusHistory?, _ iterations: [Int: Int]
  ) -> Difficulty? {
    if let cached = iterations[index] { return Difficulty(iterations: cached) }
    return record(at: index, history)?.difficulty
  }

  /// Shared ordering for the history columns: `nil` sorts last and ties keep
  /// the file order.
  private func order<T: Comparable>(
    _ left: T?, _ right: T?, _ leftIndex: Int, _ rightIndex: Int, newestFirst: Bool
  ) -> Bool {
    switch (left, right) {
    case (let lhs?, let rhs?):
      return lhs == rhs ? leftIndex < rightIndex : (newestFirst ? lhs > rhs : lhs < rhs)
    case (nil, _?):
      return false
    case (_?, nil):
      return true
    case (nil, nil):
      return leftIndex < rightIndex
    }
  }
}
