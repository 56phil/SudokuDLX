import SudokuDLXKit
import XCTest

final class CorpusTests: XCTestCase {
  private let platinumBlonde =
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000"

  func testParsesPlainAndResultLines() throws {
    let text = """
      # time limit exceeded
      \(platinumBlonde)
      534678912672195348198342567859761423426853791713924856961537284287419635345286179,534678912672195348198342567859761423426853791713924856961537284287419635345286179
      not a puzzle

      """
    let corpus = try XCTUnwrap(Corpus(name: "test", text: text))
    XCTAssertEqual(corpus.count, 2)
    XCTAssertEqual(corpus.puzzles[0].digits, platinumBlonde)
    XCTAssertEqual(corpus.puzzles[1].clueCount, 81)
  }

  func testEmptyOrUnparseableTextIsNil() {
    XCTAssertNil(Corpus(name: "test", text: ""))
    XCTAssertNil(Corpus(name: "test", text: "# only a marker\n"))
    XCTAssertNil(Corpus(name: "test", text: "123\n456\n"))
  }

  func testSearchMatchesDigitsInOrder() throws {
    let text = """
      \(platinumBlonde)
      534678912672195348198342567859761423426853791713924856961537284287419635345286179
      """
    let corpus = try XCTUnwrap(Corpus(name: "test", text: text))
    XCTAssertEqual(corpus.indices(matching: ""), [0, 1])
    XCTAssertEqual(corpus.indices(matching: "000000012"), [0])
    XCTAssertEqual(corpus.indices(matching: "534678912"), [1])
    XCTAssertEqual(corpus.indices(matching: "777"), [])
  }

  func testSearchAcceptsDotsBlanksAndPastedPairs() throws {
    let text = """
      \(platinumBlonde)
      534678912672195348198342567859761423426853791713924856961537284287419635345286179
      """
    let corpus = try XCTUnwrap(Corpus(name: "test", text: text))

    // Dots and spaces stand for the same blanks the file writes as zeros.
    XCTAssertEqual(corpus.indices(matching: "…12"), [])
    XCTAssertEqual(corpus.indices(matching: ".......12"), [0])
    XCTAssertEqual(corpus.indices(matching: "  000  000  012 "), [0])
    // Pasting a puzzle,solution line searches its puzzle half.
    XCTAssertEqual(corpus.indices(matching: "\(platinumBlonde),\(platinumBlonde)"), [0])
    // A name matches nothing instead of quietly matching everything.
    XCTAssertEqual(corpus.indices(matching: "platinum"), [])
  }

  func testBundledCorpusKeysMatchTheirDigits() throws {
    let corpus = try XCTUnwrap(CorpusLibrary.bundled())
    for index in corpus.puzzles.indices {
      XCTAssertEqual(
        corpus.puzzleKey(at: index), PuzzleKey(digits: corpus.puzzleDigits(at: index)),
        "the key at \(index) must be the digest of its digits")
    }
  }

  func testParseCountsSkippedLines() throws {
    let text = """
      # a comment

      not a puzzle
      000000000000472603030086000605000302014863075009000001502001000093600020067238040
      000000012000000003002300400001800005060070800000009000008500000900040500470006000,solution
      """
    let corpus = try XCTUnwrap(Corpus(name: "skips", text: text))
    XCTAssertEqual(corpus.count, 2)
    XCTAssertEqual(corpus.skippedLines, 1, "only the unparseable entry counts as skipped")
  }

  func testBundledCorpusIsShippedAndParses() throws {
    let corpus = try XCTUnwrap(CorpusLibrary.bundled())
    XCTAssertEqual(corpus.count, 7463)
    XCTAssertTrue(corpus.puzzles.allSatisfy { $0.clueCount > 0 })
    XCTAssertTrue(corpus.puzzles.allSatisfy { $0.digits.count == 81 })
  }

  func testBundledCorpusHasNoDuplicatePuzzles() throws {
    let corpus = try XCTUnwrap(CorpusLibrary.bundled())
    let distinct = Set(corpus.puzzles.map(\.digits))
    XCTAssertEqual(distinct.count, corpus.count, "the bundled corpus repeats a puzzle")
  }

  /// `Check` and `Hint` mark digits against the first solution the solver finds,
  /// so a bundled puzzle with a second answer would flag a valid grid as wrong.
  /// Solving with a cap of two is what proves each one has exactly one answer.
  func testBundledCorpusIsUniquelySolvable() throws {
    let corpus = try XCTUnwrap(CorpusLibrary.bundled())
    for (index, grid) in corpus.puzzles.enumerated() {
      let report = Solver.solve(grid, maxSolutions: 2, timeLimit: 0)
      XCTAssertEqual(
        report.solutions.count, 1, "puzzle \(index + 1) does not have exactly one answer")
    }
  }

  func testReadingAFileFromDisk() throws {
    let directory = FileManager.default.temporaryDirectory
    let url = directory.appendingPathComponent("corpus-fixture.txt")
    try "\(platinumBlonde)\n".write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let corpus = try XCTUnwrap(CorpusLibrary.load(contentsOf: url))
    XCTAssertEqual(corpus.count, 1)
    XCTAssertEqual(corpus.name, "corpus-fixture")
  }
}
