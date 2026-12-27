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

  func testBundledCorpusIsShippedAndParses() throws {
    let corpus = try XCTUnwrap(CorpusLibrary.bundled())
    XCTAssertEqual(corpus.count, 7463)
    XCTAssertTrue(corpus.puzzles.allSatisfy { $0.clueCount > 0 })
    XCTAssertTrue(corpus.puzzles.allSatisfy { $0.digits.count == 81 })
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
