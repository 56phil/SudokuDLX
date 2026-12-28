import Foundation

/// Per-puzzle state for the corpus, split into two stores with different
/// lifecycles:
///
/// - **Personal history** — when a puzzle was opened or solved, and the
///   person's best time. A handful of records per session.
/// - **Difficulty cache** — one node count per rated puzzle, up to the whole
///   corpus. Derived data: disposable, written in batches, and never allowed to
///   overwrite a solve.
///
/// Both are keyed by `PuzzleKey` and live as files beside each other instead of
/// in `UserDefaults`, whose single blob would reach about 1.5 MB for a fully
/// rated corpus. Ratings are coalesced and flushed on a short timer, when the
/// browser closes, or when the app leaves the foreground.
///
/// All access is from the main actor (the board model and the browser views);
/// the class is not synchronized.
public final class CorpusHistory {
  public struct Key {
    /// The `UserDefaults` blob this data used to live in. Read once, migrated,
    /// then removed.
    public static let storage = "corpus.history"
    public static let historyFile = "history.json"
    public static let ratingsFile = "ratings.bin"
  }

  private static let ratingsMagic: [UInt8] = Array("SDKR".utf8)
  private static let ratingsVersion: UInt32 = 1
  /// A rating entry is a 16-byte key followed by a 4-byte count.
  private static let ratingByteCount = 20

  private let directory: URL
  private var records: [PuzzleKey: PuzzleRecord]
  private var ratings: [PuzzleKey: Int]
  private var ratingsDirty = false

  /// `directory` is injected so a test can keep its files private; the app uses
  /// `defaultDirectory()`. `legacyDefaults` is only read when neither file
  /// exists yet, to migrate the old single-blob store.
  public init(directory: URL, legacyDefaults: UserDefaults? = nil) {
    self.directory = directory
    records = [:]
    ratings = [:]

    let historyExists = FileManager.default.fileExists(atPath: historyURL.path)
    let ratingsExists = FileManager.default.fileExists(atPath: ratingsURL.path)
    if historyExists, let data = try? Data(contentsOf: historyURL),
      let decoded = try? JSONDecoder().decode([String: PuzzleRecord].self, from: data)
    {
      for (storage, record) in decoded {
        guard let key = PuzzleKey(storageString: storage) else { continue }
        records[key] = record
      }
    }
    if ratingsExists, let data = try? Data(contentsOf: ratingsURL) {
      ratings = Self.decodeRatings(data)
    }
    if !historyExists && !ratingsExists {
      migrateLegacy(from: legacyDefaults)
    }
  }

  deinit {
    if ratingsDirty { writeRatings() }
  }

  /// Where the app keeps both files.
  public static func defaultDirectory() -> URL {
    let base =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("SudokuDLX", isDirectory: true)
  }

  /// The puzzle's record, with a cached node count folded in when the record
  /// itself carries none. A puzzle that has only been rated returns a record
  /// with just `iterations`, so the browser can show its difficulty.
  public func record(for key: PuzzleKey) -> PuzzleRecord? {
    if var record = records[key] {
      if record.iterations == nil { record.iterations = ratings[key] }
      return record
    }
    guard let iterations = ratings[key] else { return nil }
    return PuzzleRecord(iterations: iterations)
  }

  public func record(for digits: String) -> PuzzleRecord? {
    record(for: PuzzleKey(digits: digits))
  }

  public subscript(digits: String) -> PuzzleRecord? {
    record(for: digits)
  }

  /// Puzzles with personal history; cached ratings alone do not count.
  public var count: Int { records.count }

  @discardableResult
  public func markLoaded(_ digits: String, at date: Date = .now) -> PuzzleRecord {
    let key = PuzzleKey(digits: digits)
    var record = records[key] ?? PuzzleRecord()
    record.lastLoaded = date
    records[key] = record
    writeHistory()
    return self.record(for: key) ?? record
  }

  /// Records a solve, keeping the best time seen so far for the puzzle while
  /// taking the difficulty and timestamps from the latest one. A nil count
  /// leaves any known difficulty alone.
  @discardableResult
  public func markSolved(
    _ digits: String,
    seconds: TimeInterval,
    iterations: Int?,
    at date: Date = .now
  ) -> PuzzleRecord {
    let key = PuzzleKey(digits: digits)
    var record = records[key] ?? PuzzleRecord()
    record.lastSolved = date
    if let iterations {
      record.iterations = iterations
      remember(iterations, for: key)
    }
    record.solveSeconds = min(record.solveSeconds ?? seconds, seconds)
    records[key] = record
    writeHistory()
    return self.record(for: key) ?? record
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
    let key = PuzzleKey(digits: digits)
    var record = records[key] ?? PuzzleRecord()
    record.lastSolved = date
    record.iterations = iterations
    record.engineSeconds = seconds
    records[key] = record
    remember(iterations, for: key)
    writeHistory()
    return self.record(for: key) ?? record
  }

  /// Remembers a node count without claiming a solve. A cached count never
  /// overwrites a solve's count, which the engine wrote itself.
  public func cacheIterations(_ iterations: Int, for key: PuzzleKey) {
    guard records[key]?.iterations == nil, ratings[key] == nil else { return }
    ratings[key] = iterations
    scheduleRatingsFlush()
  }

  public func cacheIterations(_ iterations: Int, for digits: String) {
    cacheIterations(iterations, for: PuzzleKey(digits: digits))
  }

  /// Caches many node counts with a single coalesced write — the browser rates
  /// the whole corpus at once when the list is sorted by difficulty.
  public func cacheIterations(_ values: [PuzzleKey: Int]) {
    var changed = false
    for (key, iterations) in values
    where records[key]?.iterations == nil && ratings[key] == nil {
      ratings[key] = iterations
      changed = true
    }
    if changed { scheduleRatingsFlush() }
  }

  public func cacheIterations(_ values: [String: Int]) {
    var keyed: [PuzzleKey: Int] = [:]
    keyed.reserveCapacity(values.count)
    for (digits, iterations) in values {
      keyed[PuzzleKey(digits: digits)] = iterations
    }
    cacheIterations(keyed)
  }

  public func removeAll() {
    records.removeAll()
    ratings.removeAll()
    ratingsDirty = false
    writeHistory()
    writeRatings()
  }

  /// Writes any coalesced rating changes. Called when the browser closes and
  /// when the app leaves the foreground; the cache is disposable, so ratings
  /// stay in memory until then rather than re-encoding the file per row.
  public func flush() {
    guard ratingsDirty else { return }
    ratingsDirty = false
    writeRatings()
  }

  // MARK: Storage

  private var historyURL: URL {
    directory.appendingPathComponent(Key.historyFile)
  }

  private var ratingsURL: URL {
    directory.appendingPathComponent(Key.ratingsFile)
  }

  private func remember(_ iterations: Int, for key: PuzzleKey) {
    guard ratings[key] != iterations else { return }
    ratings[key] = iterations
    scheduleRatingsFlush()
  }

  private func scheduleRatingsFlush() {
    ratingsDirty = true
  }

  @discardableResult
  private func writeHistory() -> Bool {
    var storage: [String: PuzzleRecord] = [:]
    storage.reserveCapacity(records.count)
    for (key, record) in records {
      storage[key.storageString] = record
    }
    guard let data = try? JSONEncoder().encode(storage) else { return false }
    createDirectory()
    return (try? data.write(to: historyURL, options: .atomic)) != nil
  }

  @discardableResult
  private func writeRatings() -> Bool {
    let ordered = ratings.sorted { left, right in
      left.key.high == right.key.high
        ? left.key.low < right.key.low
        : left.key.high < right.key.high
    }
    var data = Data(Self.ratingsMagic)
    data.append(contentsOf: Self.littleEndianBytes(Self.ratingsVersion))
    data.append(contentsOf: Self.littleEndianBytes(UInt32(ordered.count)))
    data.reserveCapacity(12 + ordered.count * Self.ratingByteCount)
    for (key, iterations) in ordered {
      data.append(contentsOf: key.bytes)
      data.append(
        contentsOf: Self.littleEndianBytes(
          UInt32(bitPattern: Int32(clamping: iterations))))
    }
    createDirectory()
    return (try? data.write(to: ratingsURL, options: .atomic)) != nil
  }

  private func createDirectory() {
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  private static func decodeRatings(_ data: Data) -> [PuzzleKey: Int] {
    let bytes = [UInt8](data)
    guard bytes.count >= 12, Array(bytes[0..<4]) == ratingsMagic else { return [:] }
    guard readUInt32(bytes, at: 4) == ratingsVersion else { return [:] }
    let count = Int(readUInt32(bytes, at: 8))
    guard bytes.count == 12 + count * ratingByteCount else { return [:] }
    var ratings: [PuzzleKey: Int] = [:]
    ratings.reserveCapacity(count)
    for index in 0..<count {
      let offset = 12 + index * ratingByteCount
      guard let key = PuzzleKey(bytes: Array(bytes[offset..<offset + 16])) else { continue }
      let bits = readUInt32(bytes, at: offset + 16)
      ratings[key] = Int(Int32(bitPattern: bits))
    }
    return ratings
  }

  private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
      | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
  }

  private static func littleEndianBytes<T: FixedWidthInteger>(_ value: T) -> [UInt8] {
    let little = value.littleEndian
    return withUnsafeBytes(of: little) { Array($0) }
  }

  // MARK: Migration

  /// Splits the legacy single blob into personal history and ratings, writes
  /// both files, then drops the defaults key.
  private func migrateLegacy(from defaults: UserDefaults?) {
    guard let defaults, let data = defaults.data(forKey: Key.storage),
      let decoded = try? JSONDecoder().decode([String: PuzzleRecord].self, from: data)
    else { return }

    for (digits, stored) in decoded {
      guard Grid(digits: digits) != nil else { continue }
      let record = Self.moveLegacyEngineTime(stored)
      let key = PuzzleKey(digits: digits)
      if let iterations = record.iterations { ratings[key] = iterations }
      if record.lastLoaded != nil || record.lastSolved != nil
        || record.solveSeconds != nil || record.engineSeconds != nil
      {
        records[key] = record
      }
    }
    let wroteHistory = writeHistory()
    let wroteRatings = writeRatings()
    ratingsDirty = !wroteRatings
    // A failed write must not drop the only copy of the data.
    if wroteHistory && wroteRatings {
      defaults.removeObject(forKey: Key.storage)
    }
  }

  /// Before engine solves kept their own time, a *Solve* wrote its millisecond
  /// duration into the person's best time. No one fills 81 cells in under a
  /// second, so a sub-second "human" time on a record with no engine time is
  /// one of those and moves across.
  private static func moveLegacyEngineTime(_ record: PuzzleRecord) -> PuzzleRecord {
    guard record.engineSeconds == nil, let seconds = record.solveSeconds, seconds < 1
    else { return record }
    var migrated = record
    migrated.engineSeconds = seconds
    migrated.solveSeconds = nil
    return migrated
  }
}
