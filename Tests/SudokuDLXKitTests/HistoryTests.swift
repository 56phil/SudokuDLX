import SudokuDLXKit
import XCTest

final class HistoryTests: XCTestCase {
  private func makeDefaults() throws -> UserDefaults {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "history-tests"))
    defaults.removePersistentDomain(forName: "history-tests")
    return defaults
  }

  private func makeDirectory() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("history-tests-\(UUID().uuidString)", isDirectory: true)
  }

  private func makeHistory(_ directory: URL, _ defaults: UserDefaults) -> CorpusHistory {
    CorpusHistory(directory: directory, legacyDefaults: defaults)
  }

  private func cleanUp(_ directory: URL, _ defaults: UserDefaults) {
    defaults.removePersistentDomain(forName: "history-tests")
    try? FileManager.default.removeItem(at: directory)
  }

  func testDifficultyBuckets() {
    XCTAssertEqual(Difficulty(iterations: 0), .veryEasy)
    XCTAssertEqual(Difficulty(iterations: 35), .veryEasy)
    XCTAssertEqual(Difficulty(iterations: 36), .easy)
    XCTAssertEqual(Difficulty(iterations: 43), .easy)
    XCTAssertEqual(Difficulty(iterations: 44), .medium)
    XCTAssertEqual(Difficulty(iterations: 55), .medium)
    XCTAssertEqual(Difficulty(iterations: 56), .difficult)
    XCTAssertEqual(Difficulty(iterations: 300), .difficult)
    XCTAssertEqual(Difficulty(iterations: 301), .veryDifficult)
    XCTAssertEqual(Difficulty(iterations: 100_000), .veryDifficult)
  }

  func testDifficultyLevelsRunOneToFive() {
    XCTAssertEqual(Difficulty.allCases.map(\.rawValue), [1, 2, 3, 4, 5])
    XCTAssertTrue(Difficulty.veryEasy < Difficulty.veryDifficult)
  }

  func testSolveIterationsAreReported() throws {
    let platinum = try XCTUnwrap(
      Grid(
        digits: "000000012000000003002300400001800005060070800000009000008500000900040500470006000")
    )
    let report = Solver.solve(platinum, maxSolutions: 1)
    XCTAssertGreaterThan(report.iterations, 0, "the engine should count its search nodes")
    XCTAssertNotNil(report.iterations as Int?)
  }

  func testHistoryRemembersLoadsAndSolves() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    let digits = String(repeating: "0", count: 80) + "1"

    XCTAssertNil(history.record(for: digits))

    let loaded = Date(timeIntervalSince1970: 1_800_000_000)
    history.markLoaded(digits, at: loaded)
    XCTAssertEqual(history.record(for: digits)?.lastLoaded, loaded)

    let solved = Date(timeIntervalSince1970: 1_800_000_100)
    history.markSolved(digits, seconds: 12.5, iterations: 900, at: solved)
    let record = try XCTUnwrap(history.record(for: digits))
    XCTAssertEqual(record.lastSolved, solved)
    XCTAssertEqual(record.solveSeconds, 12.5)
    XCTAssertEqual(record.difficulty, .veryDifficult)

    // A second, slower solve keeps the best time and the latest timestamp.
    history.markSolved(digits, seconds: 30, iterations: 40, at: solved.addingTimeInterval(60))
    let updated = try XCTUnwrap(history.record(for: digits))
    XCTAssertEqual(updated.solveSeconds, 12.5, "the best time should be kept")
    XCTAssertEqual(updated.difficulty, .easy, "the difficulty follows the latest solve")
    XCTAssertEqual(updated.lastSolved, solved.addingTimeInterval(60))

    // A fresh store reads the same records back.
    let reloaded = makeHistory(directory, defaults)
    XCTAssertEqual(reloaded.record(for: digits), updated)
  }

  func testIterationCacheDoesNotOverwriteASolve() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    let digits = String(repeating: "0", count: 80) + "2"

    history.markSolved(digits, seconds: 3, iterations: 700)
    history.cacheIterations(5, for: digits)
    XCTAssertEqual(history.record(for: digits)?.iterations, 700)
  }

  func testAnEngineSolveDoesNotBecomeTheBestTime() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    let digits = String(repeating: "0", count: 80) + "3"

    history.markSolved(digits, seconds: 312, iterations: 900)
    history.markSolvedByEngine(digits, seconds: 0.002, iterations: 4)

    let record = try XCTUnwrap(history.record(for: digits))
    XCTAssertEqual(record.solveSeconds, 312, "the person's best time must survive a search")
    XCTAssertEqual(try XCTUnwrap(record.engineSeconds), 0.002, accuracy: 1e-9)
    XCTAssertEqual(record.difficulty, .veryEasy, "the node count still follows the latest solve")
    XCTAssertNotNil(record.lastSolved)
  }

  /// A store written before engine times had their own field carries the
  /// engine's milliseconds as the person's best time; loading it moves them,
  /// then the legacy blob is replaced by the two files.
  func testLegacyEngineTimingsLeaveTheBestTime() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let digits = String(repeating: "0", count: 80) + "4"
    let legacy = [
      digits: PuzzleRecord(lastSolved: Date(), solveSeconds: 0.004, iterations: 12)
    ]
    defaults.set(try JSONEncoder().encode(legacy), forKey: CorpusHistory.Key.storage)

    let record = try XCTUnwrap(makeHistory(directory, defaults).record(for: digits))
    XCTAssertNil(record.solveSeconds)
    XCTAssertEqual(try XCTUnwrap(record.engineSeconds), 0.004, accuracy: 1e-9)
    XCTAssertEqual(record.iterations, 12, "the cached difficulty must survive the move")
    XCTAssertNil(
      defaults.data(forKey: CorpusHistory.Key.storage),
      "the migrated blob must not be read a second time")
  }

  func testRatingsLiveInTheirOwnFileAndSurviveARelaunch() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    let first = String(repeating: "0", count: 80) + "5"
    let second = String(repeating: "0", count: 80) + "6"

    history.cacheIterations(11, for: first)
    history.cacheIterations([second: 700])
    XCTAssertNil(history.record(for: first)?.lastLoaded)
    XCTAssertEqual(history.count, 0, "a cached rating alone is not personal history")
    history.flush()

    let ratings = directory.appendingPathComponent(CorpusHistory.Key.ratingsFile)
    let file = directory.appendingPathComponent(CorpusHistory.Key.historyFile)
    XCTAssertTrue(FileManager.default.fileExists(atPath: ratings.path))
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: file.path),
      "ratings must not drag an empty history file along")

    let reloaded = makeHistory(directory, defaults)
    XCTAssertEqual(reloaded.record(for: first)?.iterations, 11)
    XCTAssertEqual(reloaded.record(for: second)?.difficulty, .veryDifficult)
    XCTAssertEqual(reloaded.count, 0)
  }

  func testLegacyBlobIsSplitIntoHistoryAndRatings() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let played = String(repeating: "0", count: 80) + "7"
    let rated = String(repeating: "0", count: 80) + "8"
    let junk = "not-a-puzzle"
    let loaded = Date(timeIntervalSince1970: 1_800_000_000)
    let legacy = [
      played: PuzzleRecord(lastLoaded: loaded, solveSeconds: 12, iterations: 30),
      rated: PuzzleRecord(iterations: 900),
      junk: PuzzleRecord(iterations: 5),
    ]
    defaults.set(try JSONEncoder().encode(legacy), forKey: CorpusHistory.Key.storage)

    let history = makeHistory(directory, defaults)
    XCTAssertEqual(history.count, 1, "only the played puzzle is personal history")
    XCTAssertEqual(history.record(for: played)?.solveSeconds, 12)
    XCTAssertEqual(history.record(for: played)?.lastLoaded, loaded)
    XCTAssertEqual(history.record(for: played)?.iterations, 30)
    XCTAssertEqual(history.record(for: rated)?.iterations, 900)
    XCTAssertNil(history.record(for: rated)?.lastLoaded, "a rating-only record stays anonymous")
    XCTAssertNil(history.record(for: junk), "an unparseable legacy key is dropped")
    XCTAssertNil(defaults.data(forKey: CorpusHistory.Key.storage))

    let historyData = try Data(
      contentsOf: directory.appendingPathComponent(CorpusHistory.Key.historyFile))
    let stored = try JSONDecoder().decode([String: PuzzleRecord].self, from: historyData)
    XCTAssertNotNil(stored[PuzzleKey(digits: played).storageString])
    XCTAssertNil(
      stored[PuzzleKey(digits: rated).storageString],
      "the bulk rating must not be written into the personal history file")
  }

  func testRatingsFileIsCompact() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    for index in 0..<100 {
      history.cacheIterations(index, for: String(format: "%081d", index))
    }
    history.flush()

    let url = directory.appendingPathComponent(CorpusHistory.Key.ratingsFile)
    let size = try Data(contentsOf: url).count
    XCTAssertEqual(size, 12 + 100 * 20, "16-byte key + 4-byte count per rating")
  }

  func testASolveWithoutACountKeepsTheKnownDifficulty() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let history = makeHistory(directory, defaults)
    let digits = String(repeating: "0", count: 80) + "1"

    history.markSolved(digits, seconds: 3, iterations: 700)
    history.markSolved(digits, seconds: 4, iterations: nil)

    let record = try XCTUnwrap(history.record(for: digits))
    XCTAssertEqual(record.iterations, 700, "an unrated solve must not erase the difficulty")
    XCTAssertEqual(record.solveSeconds, 3, "the best time still follows the latest solve")
  }

  func testAFailedMigrationKeepsTheLegacyBlob() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    let digits = String(repeating: "0", count: 80) + "2"
    let legacy = [digits: PuzzleRecord(solveSeconds: 12, iterations: 30)]
    defaults.set(try JSONEncoder().encode(legacy), forKey: CorpusHistory.Key.storage)

    // A file where the store's directory should be: every write fails.
    try Data("blocker".utf8).write(to: directory)
    let blocked = makeHistory(directory, defaults)
    XCTAssertEqual(blocked.record(for: digits)?.solveSeconds, 12)
    XCTAssertNotNil(
      defaults.data(forKey: CorpusHistory.Key.storage),
      "a failed write must leave the only copy of the data in place")

    try FileManager.default.removeItem(at: directory)
    let retried = makeHistory(directory, defaults)
    XCTAssertEqual(retried.record(for: digits)?.solveSeconds, 12)
    XCTAssertNil(
      defaults.data(forKey: CorpusHistory.Key.storage),
      "a successful migration removes the legacy blob")
  }

  func testCorruptRatingsFileIsIgnoredAndReplaced() throws {
    let defaults = try makeDefaults()
    let directory = makeDirectory()
    defer { cleanUp(directory, defaults) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data([0, 1, 2]).write(
      to: directory.appendingPathComponent(CorpusHistory.Key.ratingsFile))
    let digits = String(repeating: "0", count: 80) + "9"

    let history = makeHistory(directory, defaults)
    XCTAssertNil(history.record(for: digits))
    history.cacheIterations(42, for: digits)
    history.flush()
    XCTAssertEqual(makeHistory(directory, defaults).record(for: digits)?.iterations, 42)
  }
}
