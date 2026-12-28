import SudokuDLXKit
import XCTest

final class HistoryTests: XCTestCase {
  func testDifficultyBuckets() {
    XCTAssertEqual(Difficulty(iterations: 0), .veryEasy)
    XCTAssertEqual(Difficulty(iterations: 40), .veryEasy)
    XCTAssertEqual(Difficulty(iterations: 41), .easy)
    XCTAssertEqual(Difficulty(iterations: 45), .easy)
    XCTAssertEqual(Difficulty(iterations: 46), .medium)
    XCTAssertEqual(Difficulty(iterations: 50), .medium)
    XCTAssertEqual(Difficulty(iterations: 51), .difficult)
    XCTAssertEqual(Difficulty(iterations: 100), .difficult)
    XCTAssertEqual(Difficulty(iterations: 101), .veryDifficult)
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
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "history-tests"))
    defaults.removePersistentDomain(forName: "history-tests")
    let history = CorpusHistory(defaults: defaults)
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
    XCTAssertEqual(updated.difficulty, .veryEasy, "the difficulty follows the latest solve")
    XCTAssertEqual(updated.lastSolved, solved.addingTimeInterval(60))

    // A fresh store reads the same records back.
    let reloaded = CorpusHistory(defaults: defaults)
    XCTAssertEqual(reloaded.record(for: digits), updated)

    defaults.removePersistentDomain(forName: "history-tests")
  }

  func testIterationCacheDoesNotOverwriteASolve() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "history-tests"))
    defaults.removePersistentDomain(forName: "history-tests")
    let history = CorpusHistory(defaults: defaults)
    let digits = String(repeating: "0", count: 80) + "2"

    history.markSolved(digits, seconds: 3, iterations: 700)
    history.cacheIterations(5, for: digits)
    XCTAssertEqual(history.record(for: digits)?.iterations, 700)

    defaults.removePersistentDomain(forName: "history-tests")
  }

  func testAnEngineSolveDoesNotBecomeTheBestTime() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "history-tests"))
    defaults.removePersistentDomain(forName: "history-tests")
    let history = CorpusHistory(defaults: defaults)
    let digits = String(repeating: "0", count: 80) + "3"

    history.markSolved(digits, seconds: 312, iterations: 900)
    history.markSolvedByEngine(digits, seconds: 0.002, iterations: 4)

    let record = try XCTUnwrap(history.record(for: digits))
    XCTAssertEqual(record.solveSeconds, 312, "the person's best time must survive a search")
    XCTAssertEqual(try XCTUnwrap(record.engineSeconds), 0.002, accuracy: 1e-9)
    XCTAssertEqual(record.difficulty, .veryEasy, "the node count still follows the latest solve")
    XCTAssertNotNil(record.lastSolved)

    defaults.removePersistentDomain(forName: "history-tests")
  }

  /// A store written before engine times had their own field carries the
  /// engine's milliseconds as the person's best time; loading it moves them.
  func testLegacyEngineTimingsLeaveTheBestTime() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "history-tests"))
    defaults.removePersistentDomain(forName: "history-tests")
    let digits = String(repeating: "0", count: 80) + "4"
    let legacy = [
      digits: PuzzleRecord(lastSolved: Date(), solveSeconds: 0.004, iterations: 12)
    ]
    defaults.set(try JSONEncoder().encode(legacy), forKey: CorpusHistory.Key.storage)

    let record = try XCTUnwrap(CorpusHistory(defaults: defaults).record(for: digits))
    XCTAssertNil(record.solveSeconds)
    XCTAssertEqual(try XCTUnwrap(record.engineSeconds), 0.004, accuracy: 1e-9)
    XCTAssertEqual(record.iterations, 12, "the cached difficulty must survive the move")

    defaults.removePersistentDomain(forName: "history-tests")
  }
}
