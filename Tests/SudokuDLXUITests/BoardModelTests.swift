import SudokuDLXKit
import SudokuDLXUI
import XCTest

@MainActor
final class BoardModelTests: XCTestCase {
  private let platinumBlonde =
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000"

  /// A fresh defaults suite per test, so no test sees the app's real state or
  /// another test's session.
  private func makeDefaults() -> (UserDefaults, String) {
    let name = "board-model-tests-\(UUID().uuidString)"
    return (UserDefaults(suiteName: name)!, name)
  }

  /// A model backed by `defaults`. The empty corpus keeps the initial draw off
  /// the bundled 7,463 puzzles; each test loads its own grid.
  private func makeModel(_ defaults: UserDefaults) -> BoardModel {
    BoardModel(defaults: defaults, corpus: Corpus(name: "Test", puzzles: []))
  }

  private func puzzle() throws -> Grid {
    try XCTUnwrap(Grid(digits: platinumBlonde))
  }

  /// Waits for an off-main-actor check or hint to land. The engine answers in
  /// well under the 10 ms step for these puzzles.
  private func waitForAnalysis(_ model: BoardModel) async throws {
    for _ in 0..<300 where model.isChecking {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertFalse(model.isChecking, "analysis did not finish")
  }

  func testUndoRestoresWhatClearWiped() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let model = makeModel(defaults)
    model.load(grid)

    model.clearAll()
    XCTAssertTrue(model.grid.isEmpty)
    XCTAssertTrue(model.canUndo)

    model.undo()
    XCTAssertEqual(model.grid, grid)
  }

  /// Clear is an edit even on an empty grid: it must end the redo branch, or a
  /// later Redo would replay a digit onto the wiped board.
  func testClearEndsARedoBranchEvenWhenTheGridIsEmpty() {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)

    model.load(Grid())
    model.selected = 0
    model.enter(5)
    model.undo()
    XCTAssertTrue(model.grid.isEmpty)
    XCTAssertTrue(model.canRedo)

    model.clearAll()
    XCTAssertFalse(model.canRedo, "Clear should end the redo branch")

    model.redo()
    XCTAssertTrue(model.grid.isEmpty, "a stale redo must not bring the digit back")
  }

  func testANewEditEndsTheRedoBranch() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0

    model.enter(8)
    model.undo()
    XCTAssertTrue(model.canRedo)

    model.enter(9)
    XCTAssertFalse(model.canRedo)
    XCTAssertEqual(model.grid[0], 9)
  }

  func testSessionSurvivesAFreshModel() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }

    let first = makeModel(defaults)
    first.load(try puzzle())
    first.selected = 0
    first.enter(8)
    XCTAssertFalse(first.isClue(0))

    let second = makeModel(defaults)
    XCTAssertEqual(second.grid, first.grid)
    XCTAssertEqual(second.grid[0], 8)
    XCTAssertFalse(second.isClue(0), "a typed digit must not come back as a clue")
    XCTAssertTrue(second.isClue(8), "the puzzle's own clues stay clues")
  }

  func testSolutionCountTextFollowsTheLimit() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let model = makeModel(defaults)
    model.load(grid)

    model.solutions = [grid]
    model.status = .solved
    XCTAssertEqual(model.statusText, "Unique solution")

    model.solutions = [grid, grid]
    model.solutionLimit = 2
    XCTAssertEqual(model.statusText, "2+ solutions")

    model.solutionLimit = 10
    XCTAssertEqual(model.statusText, "2 solutions")
  }

  // MARK: Pencil marks

  func testNotesToggleAndUndoOneAtATime() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0
    model.notesMode = true

    model.enter(3)
    model.enter(5)
    XCTAssertEqual(model.grid[0], 0, "a note must not fill the cell")
    XCTAssertTrue(model.hasCandidate(3, at: 0))
    XCTAssertTrue(model.hasCandidate(5, at: 0))

    model.undo()
    XCTAssertTrue(model.hasCandidate(3, at: 0))
    XCTAssertFalse(model.hasCandidate(5, at: 0))
  }

  func testClearSelectedClearsNotesOnAnEmptyCell() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0
    model.toggleNote(4)
    XCTAssertTrue(model.hasCandidate(4, at: 0))

    model.clearSelected()
    XCTAssertEqual(model.candidates[0], 0)
    XCTAssertEqual(model.grid[0], 0)
  }

  func testNotesSurviveAFreshModel() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }

    let first = makeModel(defaults)
    first.load(try puzzle())
    first.selected = 0
    first.toggleNote(3)
    first.toggleNote(7)

    let second = makeModel(defaults)
    XCTAssertTrue(second.hasCandidate(3, at: 0))
    XCTAssertTrue(second.hasCandidate(7, at: 0))
    XCTAssertFalse(second.hasCandidate(1, at: 0))
  }

  // MARK: Check and hint

  func testCheckMarksAWrongDigitAndAcceptsTheRightOne() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0

    model.enter(5)
    XCTAssertFalse(model.conflicts.contains(0), "5 must not clash with a clue")
    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.wrongCells, [0])
    XCTAssertEqual(model.statusText, "1 wrong digit.")

    model.clearSelected()
    model.enter(8)
    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertTrue(model.wrongCells.isEmpty)
    XCTAssertEqual(model.statusText, "All entered digits are correct.")
  }

  func testHintFillsTheSelectedCellAsAnUndoableEntry() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0

    model.hint()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.grid[0], 8)
    XCTAssertFalse(model.isClue(0))

    model.undo()
    XCTAssertEqual(model.grid[0], 0)
  }

  // MARK: Drawing

  func testRandomDrawAvoidsTheCurrentPuzzleAndPrefersUnplayed() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let first = try puzzle()
    let second = try XCTUnwrap(
      Grid(
        digits: "530070000600195000098000060800060003400803001700020006060000280000419005000080079")
    )
    let third = try XCTUnwrap(
      Grid(
        digits: "100007090030020008009600500005300900010080002600004000300000010040000007007000300")
    )

    let model = BoardModel(
      defaults: defaults, corpus: Corpus(name: "Test", puzzles: [first, second, third]))
    model.history.removeAll()
    model.load(first)
    model.history.markLoaded(second.digits)

    model.loadRandomPuzzle()
    XCTAssertEqual(model.grid, third, "the only never-opened puzzle should be drawn")
    XCTAssertEqual(model.sampleName, "Puzzle 3")

    model.loadRandomPuzzle()
    XCTAssertNotEqual(model.grid, third, "a draw must not repeat the puzzle on screen")
  }
}
