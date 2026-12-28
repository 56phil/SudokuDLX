import Foundation

/// Per-puzzle history for the corpus, kept in the defaults as one JSON object.
///
/// Records are keyed by the puzzle's 81 digits rather than its position, so a
/// record survives the corpus being replaced or reordered. Only puzzles that
/// have been opened are stored, so the blob stays small.
public final class CorpusHistory {
  public struct Key {
    public static let storage = "corpus.history"
  }

  private let defaults: UserDefaults
  private var records: [String: PuzzleRecord]

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    guard let data = defaults.data(forKey: Key.storage),
      let decoded = try? JSONDecoder().decode([String: PuzzleRecord].self, from: data)
    else {
      records = [:]
      return
    }
    // Before engine solves kept their own time, a *Solve* wrote its
    // millisecond duration into the person's best time. No one fills 81 cells
    // in under a second, so a sub-second "human" time on a record with no
    // engine time is one of those and moves across on load.
    records = decoded.mapValues { record in
      guard record.engineSeconds == nil, let seconds = record.solveSeconds, seconds < 1
      else { return record }
      var migrated = record
      migrated.engineSeconds = seconds
      migrated.solveSeconds = nil
      return migrated
    }
  }

  public func record(for digits: String) -> PuzzleRecord? {
    records[digits]
  }

  public subscript(digits: String) -> PuzzleRecord? {
    records[digits]
  }

  public var count: Int { records.count }

  @discardableResult
  public func markLoaded(_ digits: String, at date: Date = .now) -> PuzzleRecord {
    var record = records[digits] ?? PuzzleRecord()
    record.lastLoaded = date
    records[digits] = record
    save()
    return record
  }

  /// Records a solve, keeping the best time seen so far for the puzzle while
  /// taking the difficulty and timestamps from the latest one.
  @discardableResult
  public func markSolved(
    _ digits: String,
    seconds: TimeInterval,
    iterations: Int,
    at date: Date = .now
  ) -> PuzzleRecord {
    var record = records[digits] ?? PuzzleRecord()
    record.lastSolved = date
    record.iterations = iterations
    if let best = record.solveSeconds {
      record.solveSeconds = min(best, seconds)
    } else {
      record.solveSeconds = seconds
    }
    records[digits] = record
    save()
    return record
  }

  /// Records that the engine solved the puzzle: the date and the node count
  /// are kept, but `solveSeconds` is left alone — a search that takes
  /// milliseconds must not become a best time no one can beat.
  @discardableResult
  public func markSolvedByEngine(
    _ digits: String,
    seconds: TimeInterval,
    iterations: Int,
    at date: Date = .now
  ) -> PuzzleRecord {
    var record = records[digits] ?? PuzzleRecord()
    record.lastSolved = date
    record.iterations = iterations
    record.engineSeconds = seconds
    records[digits] = record
    save()
    return record
  }

  /// Remembers the node count without claiming a solve — used when the browser
  /// needs the difficulty of a puzzle nobody has played yet.
  public func cacheIterations(_ iterations: Int, for digits: String) {
    var record = records[digits] ?? PuzzleRecord()
    guard record.iterations == nil else { return }
    record.iterations = iterations
    records[digits] = record
    save()
  }

  /// Caches many node counts with a single write — the browser rates the whole
  /// corpus at once when the list is sorted by difficulty.
  public func cacheIterations(_ values: [String: Int]) {
    var changed = false
    for (digits, iterations) in values where records[digits]?.iterations == nil {
      var record = records[digits] ?? PuzzleRecord()
      record.iterations = iterations
      records[digits] = record
      changed = true
    }
    if changed { save() }
  }

  public func removeAll() {
    records.removeAll()
    save()
  }

  private func save() {
    guard let data = try? JSONEncoder().encode(records) else { return }
    defaults.set(data, forKey: Key.storage)
  }
}
