import SudokuDLXKit
import XCTest

final class CorpusSortTests: XCTestCase {
  private let puzzles = [
    "000000000000472603030086000605000302014863075009000001502001000093600020067238040",
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000",
    "534678912672195348198342567859761423426853791713924856961537284287419635345286179",
  ]

  private func makeCorpus() -> Corpus {
    Corpus(name: "test", puzzles: puzzles.compactMap(Grid.init(digits:)))
  }

  private func makeHistory() throws -> CorpusHistory {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "sort-tests"))
    defaults.removePersistentDomain(forName: "sort-tests")
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sort-tests-\(UUID().uuidString)", isDirectory: true)
    let history = CorpusHistory(directory: directory, legacyDefaults: defaults)
    // Puzzle 0: solved long ago, quickly. Puzzle 1: solved recently, slowly.
    history.markLoaded(puzzles[0], at: Date(timeIntervalSince1970: 1_000))
    history.markLoaded(puzzles[1], at: Date(timeIntervalSince1970: 3_000))
    history.markLoaded(puzzles[2], at: Date(timeIntervalSince1970: 2_000))
    history.markSolved(
      puzzles[0], seconds: 1, iterations: 600, at: Date(timeIntervalSince1970: 2_000))
    history.markSolved(
      puzzles[1], seconds: 5, iterations: 20, at: Date(timeIntervalSince1970: 4_000))
    return history
  }

  func testCorpusOrderIsFileOrder() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    XCTAssertEqual(corpus.indices(matching: "", sortedBy: .corpus, history: history), [0, 1, 2])
  }

  func testDifficultyOrderUsesHistoryAndComputedCounts() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    // Puzzle 2 has no history: its node count is supplied by the browser.
    let iterations = [2: 5_000]

    let order = corpus.indices(
      matching: "", sortedBy: .difficulty, history: history, iterations: iterations)
    XCTAssertEqual(order, [1, 0, 2], "easy (20 nodes), difficult (600), very difficult (5000)")
  }

  func testDifficultyPutsUnratedPuzzlesLast() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    let order = corpus.indices(matching: "", sortedBy: .difficulty, history: history)
    XCTAssertEqual(order, [1, 0, 2], "an unrated puzzle sorts after the rated ones")
  }

  func testRecentOrdersAreNewestFirst() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    XCTAssertEqual(
      corpus.indices(matching: "", sortedBy: .recentlyOpened, history: history), [1, 2, 0])
    XCTAssertEqual(
      corpus.indices(matching: "", sortedBy: .recentlySolved, history: history), [1, 0, 2],
      "never-solved puzzles come last")
  }

  func testFastestSolvedIsAscending() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    XCTAssertEqual(
      corpus.indices(matching: "", sortedBy: .fastestSolved, history: history), [0, 1, 2])
  }

  func testSortingAppliesToASearchResult() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()
    let matched = corpus.indices(
      matching: "534678912", sortedBy: .recentlyOpened, history: history)
    XCTAssertEqual(matched, [2])
  }

  func testReversingFlipsEveryOrder() throws {
    let corpus = makeCorpus()
    let history = try makeHistory()

    XCTAssertEqual(
      corpus.indices(matching: "", sortedBy: .corpus, history: history, reversed: true),
      [2, 1, 0])
    XCTAssertEqual(
      corpus.indices(
        matching: "", sortedBy: .difficulty, history: history, iterations: [2: 5_000],
        reversed: true),
      [2, 0, 1], "the difficult-first order is the mirror of easy-first")
    XCTAssertEqual(
      corpus.indices(matching: "", sortedBy: .fastestSolved, history: history, reversed: true),
      [2, 1, 0], "slowest first")
  }

  func testBulkIterationCacheWritesOnce() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: "sort-tests"))
    defaults.removePersistentDomain(forName: "sort-tests")
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sort-tests-\(UUID().uuidString)", isDirectory: true)
    let history = CorpusHistory(directory: directory, legacyDefaults: defaults)

    history.cacheIterations([puzzles[0]: 10, puzzles[1]: 60])
    XCTAssertEqual(history.record(for: puzzles[0])?.iterations, 10)
    XCTAssertEqual(history.record(for: puzzles[1])?.difficulty, .difficult)

    // An existing solve is not overwritten by a cached count.
    history.markSolved(puzzles[0], seconds: 2, iterations: 900)
    history.cacheIterations([puzzles[0]: 1])
    XCTAssertEqual(history.record(for: puzzles[0])?.iterations, 900)

    history.flush()
    let reloaded = CorpusHistory(directory: directory, legacyDefaults: defaults)
    XCTAssertEqual(reloaded.record(for: puzzles[0])?.iterations, 900)
    XCTAssertEqual(reloaded.record(for: puzzles[1])?.iterations, 60)

    defaults.removePersistentDomain(forName: "sort-tests")
    try? FileManager.default.removeItem(at: directory)
  }
}
