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
}
