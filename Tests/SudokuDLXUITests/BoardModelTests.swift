import SudokuDLXKit
import XCTest

@testable import SudokuDLXUI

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

  /// History files go to a throwaway directory: a test must never read or
  /// write the app's real history.
  private func makeHistory() -> CorpusHistory {
    CorpusHistory(
      directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("board-model-tests-\(UUID().uuidString)", isDirectory: true))
  }

  /// A model backed by `defaults`. The empty corpus keeps the initial draw off
  /// the bundled 7,463 puzzles; each test loads its own grid.
  private func makeModel(_ defaults: UserDefaults) -> BoardModel {
    BoardModel(
      defaults: defaults, history: makeHistory(), corpus: Corpus(name: "Test", puzzles: []))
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

  /// Waits for a solve started by `solve()` to land.
  private func waitForSolve(_ model: BoardModel) async throws {
    for _ in 0..<500 where model.isSolving {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertFalse(model.isSolving, "the solve did not finish")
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

  func testSolutionTextFollowsTheSearchNotThePicker() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)

    // Platinum Blonde is unique, and a cap of two is enough to prove it.
    model.load(try puzzle())
    model.solutionLimit = 2
    model.solve()
    try await waitForSolve(model)
    XCTAssertEqual(model.solutions.count, 1)
    XCTAssertEqual(model.statusText, "Unique solution")

    // A cap of one cannot tell one answer from many, so it must not claim
    // uniqueness either.
    model.load(Grid())
    model.solutionLimit = 1
    model.solve()
    try await waitForSolve(model)
    XCTAssertEqual(model.solutions.count, 1)
    XCTAssertEqual(model.statusText, "At least one solution")

    // And a later picker change must not rewrite what the search proved.
    model.load(Grid())
    model.solutionLimit = 2
    model.solve()
    try await waitForSolve(model)
    XCTAssertEqual(model.statusText, "2+ solutions")
    model.solutionLimit = 10
    XCTAssertEqual(
      model.statusText, "2+ solutions",
      "the label must follow the cap that produced the answers")
  }

  func testAnEngineSolveDoesNotBecomeTheBestTime() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let model = makeModel(defaults)
    model.load(grid)

    model.solve()
    try await waitForSolve(model)
    XCTAssertEqual(model.status, .solved)

    let record = try XCTUnwrap(model.history.record(for: grid.digits))
    XCTAssertNotNil(record.lastSolved, "the puzzle should count as solved")
    XCTAssertNil(record.solveSeconds, "a millisecond search is not a person's best time")
    XCTAssertNotNil(record.engineSeconds)
  }

  func testAnEngineSolveKeepsThePersonsBestTime() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let solution = try XCTUnwrap(Solver.solve(grid, maxSolutions: 1).solutions.first)
    let blank = 40
    var almost = solution
    almost[blank] = 0

    let model = makeModel(defaults)
    model.load(almost)
    model.enter(solution[blank])
    let handTime = try XCTUnwrap(model.handSolveSeconds)
    XCTAssertEqual(
      try XCTUnwrap(model.history.record(for: almost.digits)).solveSeconds, handTime)

    model.solve()
    try await waitForSolve(model)

    let record = try XCTUnwrap(model.history.record(for: almost.digits))
    XCTAssertEqual(record.solveSeconds, handTime, "Solve must not overwrite the person's time")
    let engineRecord = try XCTUnwrap(model.history.record(for: solution.digits))
    XCTAssertNotNil(engineRecord.engineSeconds)
  }

  func testCorrectingAGivenUpdatesThePuzzleIdentity() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let model = makeModel(defaults)
    model.load(grid)
    let clue = 8
    model.selected = clue
    model.editingGivens = true

    model.enter(3)
    var corrected = grid
    corrected[clue] = 3
    XCTAssertEqual(model.puzzleDigits, corrected.digits, "the corrected clue is the puzzle now")
    XCTAssertFalse(model.hasWork, "a corrected clue is not work a swap would lose")

    model.undo()
    XCTAssertEqual(model.puzzleDigits, grid.digits, "undo restores the puzzle's identity")

    model.clearSelected()
    var erased = grid
    erased[clue] = 0
    XCTAssertEqual(model.puzzleDigits, erased.digits, "an erased clue changes the puzzle too")
    XCTAssertFalse(model.hasWork)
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

  func testAHintAndACheckEachCostTwoSeconds() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    // A paused clock isolates the penalty from the seconds the test itself
    // spends waiting for the engine.
    model.pauseHandTimer()
    let base = model.handSolveTime()

    model.selected = 0
    model.hint()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.grid[0], 8)
    XCTAssertEqual(model.handSolveTime(), base + 2, accuracy: 0.001)

    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.statusText, "All entered digits are correct.")
    XCTAssertEqual(model.handSolveTime(), base + 4, accuracy: 0.001)

    model.undo()
    XCTAssertEqual(
      model.handSolveTime(), base + 2, accuracy: 0.001,
      "undo restores the clock, so the hint's penalty is not refunded twice over")
  }

  func testTheTimerLabelShowsAndRemembersTheHelpPenalty() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.pauseHandTimer()
    XCTAssertFalse(model.handSolveLabel().contains("+"), "no help used, no suffix")

    model.selected = 0
    model.hint()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.helpPenaltySeconds, 2)
    XCTAssertTrue(model.handSolveLabel().hasSuffix(" · +2s"), model.handSolveLabel())

    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertTrue(model.handSolveLabel().hasSuffix(" · +4s"), model.handSolveLabel())

    let relaunched = makeModel(defaults)
    XCTAssertEqual(relaunched.helpPenaltySeconds, 4, "the help taken must survive a relaunch")
    XCTAssertTrue(relaunched.handSolveLabel().hasSuffix(" · +4s"), relaunched.handSolveLabel())

    relaunched.load(try puzzle())
    XCTAssertEqual(relaunched.helpPenaltySeconds, 0, "a new puzzle starts unhelped")
    XCTAssertFalse(relaunched.handSolveLabel().contains("+"))
  }

  func testAHelpThatAnswersNothingIsFree() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.pauseHandTimer()
    let base = model.handSolveTime()

    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.statusText, "No digits entered yet.")
    XCTAssertEqual(model.handSolveTime(), base, accuracy: 0.001, "nothing was checked")

    // Row 1 ends in a 2, so making the given before it a 2 kills the puzzle.
    model.editingGivens = true
    model.selected = 7
    model.enter(2)
    model.selected = 0
    model.hint()
    try await waitForAnalysis(model)
    XCTAssertEqual(
      model.statusText, "The clues contradict each other; no hint available.")
    XCTAssertEqual(model.handSolveTime(), base, accuracy: 0.001, "no hint was given")
  }

  // MARK: Clues, selection and the clock

  func testCluesCannotBeOverwrittenOrErased() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    let grid = try puzzle()
    model.load(grid)
    let clue = 8
    XCTAssertTrue(model.isClue(clue))
    model.selected = clue

    model.enter(5)
    XCTAssertEqual(model.grid[clue], grid[clue], "typing over a clue must not change the puzzle")
    XCTAssertTrue(model.isClue(clue), "the cell must stay a clue")

    model.clearSelected()
    XCTAssertEqual(model.grid[clue], grid[clue], "erasing a clue must not change the puzzle")
    XCTAssertFalse(model.canUndo, "a rejected edit must not reach the undo timeline")
  }

  func testTheGivenEditorCorrectsAndRemovesGivens() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    let grid = try puzzle()
    model.load(grid)
    let clue = 8
    model.selected = clue
    model.editingGivens = true

    model.enter(3)
    XCTAssertEqual(model.grid[clue], 3, "the given editor should correct a clue")
    XCTAssertTrue(model.isClue(clue), "a corrected given stays part of the puzzle")

    model.undo()
    XCTAssertEqual(model.grid[clue], grid[clue])
    XCTAssertTrue(model.isClue(clue), "undo must restore the given")

    model.clearSelected()
    XCTAssertEqual(model.grid[clue], 0, "erasing a given removes it from the puzzle")
    XCTAssertFalse(model.isClue(clue))
  }

  func testTimerVisibilityIsRemembered() {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let first = makeModel(defaults)
    XCTAssertTrue(first.showsTimer, "the timer is shown by default")
    first.showsTimer = false

    let second = makeModel(defaults)
    XCTAssertFalse(second.showsTimer, "the choice should survive a relaunch")
  }

  func testSessionRestoresTheSampleName() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    let sample = try XCTUnwrap(model.samples.first)
    model.load(sample)

    let restored = makeModel(defaults)
    XCTAssertEqual(
      restored.sampleName, sample.name,
      "a relaunch should keep the sample's name instead of calling it untitled")
  }

  func testArrowFromNoSelectionSelectsTheFirstCell() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = nil

    model.moveSelection(row: 1, column: 0)
    XCTAssertEqual(model.selected, 0, "the first arrow press only establishes a selection")
  }

  func testCheckAnnouncesItsResultAndTypingDoesNot() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0

    model.enter(5)
    XCTAssertNil(model.announcement, "typing a digit must not announce anything")

    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.announcement?.text, "1 wrong digit.")
    let firstID = try XCTUnwrap(model.announcement?.id)

    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertEqual(model.announcement?.text, "1 wrong digit.")
    XCTAssertNotEqual(
      model.announcement?.id, firstID, "the same result twice must still be announced")
  }

  func testSolveAnnouncesTheResult() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.solutionLimit = 2

    model.solve()
    try await waitForSolve(model)
    XCTAssertEqual(model.announcement?.text, "Unique solution")
  }

  func testImportReportsAFailureAndSkippedLines() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("import-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    model.importCorpus(from: directory.appendingPathComponent("missing.txt"))
    XCTAssertNil(model.browserCorpus)
    XCTAssertNotNil(model.importFailure, "a file with no puzzles must be reported")

    let file = directory.appendingPathComponent("puzzles.txt")
    try """
    # a comment
    not a puzzle
    000000000000472603030086000605000302014863075009000001502001000093600020067238040
    """.write(to: file, atomically: true, encoding: .utf8)

    model.importCorpus(from: file)
    XCTAssertNil(model.importFailure)
    XCTAssertEqual(model.browserCorpus?.count, 1)
    XCTAssertEqual(model.browserCorpus?.skippedLines, 1)
  }

  func testLoadSelectsTheFirstEmptyCell() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)

    model.load(try puzzle())
    XCTAssertEqual(model.selected, 0, "the pad needs a target as soon as a puzzle loads")
  }

  func testHandSolveClockPausesAndSurvivesARelaunch() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let first = makeModel(defaults)
    first.load(try puzzle())

    first.pauseHandTimer()
    XCTAssertFalse(first.isTiming, "a paused clock is not running")
    let banked = first.handSolveTime()

    let second = makeModel(defaults)
    XCTAssertTrue(second.isTiming, "a restored puzzle should resume its clock")
    XCTAssertGreaterThanOrEqual(
      second.handSolveTime(), banked, "the clock must not restart at zero")
    XCTAssertLessThan(second.handSolveTime(), banked + 1)
  }

  func testCompletingByHandStopsTheClock() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let solution = try XCTUnwrap(Solver.solve(grid, maxSolutions: 1).solutions.first)
    let blank = 40
    var almost = solution
    almost[blank] = 0

    let model = makeModel(defaults)
    model.load(almost)
    XCTAssertEqual(model.selected, blank)

    model.enter(solution[blank])
    XCTAssertTrue(model.grid.isSolved)
    XCTAssertFalse(model.isTiming, "the clock should stop when the grid is complete")
    XCTAssertNotNil(model.handSolveSeconds)
    XCTAssertTrue(model.isCompleteByHand, "finishing the grid should offer the next one")
    XCTAssertTrue(model.statusText.hasPrefix("Solved in "), model.statusText)
    XCTAssertTrue(
      model.announcement?.text.hasPrefix("Solved in ") ?? false,
      "finishing the grid should be announced")

    model.showsTimer = false
    XCTAssertEqual(model.statusText, "Solved", "a hidden timer should not leak the time")
  }

  // MARK: Solving flow

  func testSolvingLeavesTheGridOnScreen() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())
    model.selected = 0
    model.enter(8)

    model.solve()
    for _ in 0..<500 where model.isSolving {
      try await Task.sleep(for: .milliseconds(10))
    }

    XCTAssertFalse(model.isSolving)
    XCTAssertEqual(model.status, .solved)
    XCTAssertEqual(model.solutions.count, 1)
    XCTAssertFalse(model.showsSolution, "the answer should wait for the Solution button")
    XCTAssertEqual(model.grid[0], 8, "the user's grid must stay on screen")
  }

  func testLoadingAPuzzleCanBeUndone() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    let first = try puzzle()
    let second = try XCTUnwrap(
      Grid(
        digits: "530070000600195000098000060800060003400803001700020006060000280000419005000080079")
    )

    model.load(first)
    model.selected = 0
    model.enter(5)
    model.load(second)
    XCTAssertEqual(model.grid, second)

    model.undo()
    XCTAssertEqual(model.grid[0], 5, "undo should bring back the replaced puzzle with its digit")
    XCTAssertEqual(model.puzzleDigits, first.digits, "with its identity")
    XCTAssertTrue(model.canRedo)

    model.redo()
    XCTAssertEqual(model.grid, second)
  }

  func testHintNeedsAnEmptySelectedCell() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())

    model.selected = nil
    XCTAssertFalse(model.canHint)
    model.selected = 0
    XCTAssertTrue(model.canHint, "the first cell is empty")
    model.selected = 8
    XCTAssertFalse(model.canHint, "a clue is not a target")

    model.solutions = [model.grid]
    model.showsSolution = true
    XCTAssertFalse(model.canHint)
    XCTAssertFalse(model.canCheck, "checking behind an answer is confusing")
  }

  func testSolveReportsDifficultyAndSearchSize() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())

    model.solve()
    for _ in 0..<500 where model.isSolving {
      try await Task.sleep(for: .milliseconds(10))
    }

    let nodes = try XCTUnwrap(model.solutionNodes)
    XCTAssertEqual(
      model.solveDetailText, "\(Difficulty(iterations: nodes).title) · \(nodes) nodes",
      "the status should name difficulty and search size, not microseconds")

    model.selected = 0
    model.enter(8)
    XCTAssertNil(model.solveDetailText, "editing the grid should clear the last report")
  }

  func testAHandSolveKeepsThePuzzlesDifficulty() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let solution = try XCTUnwrap(Solver.solve(grid, maxSolutions: 1).solutions.first)
    let blank = 40
    var almost = solution
    almost[blank] = 0
    let expected = Solver.solve(almost, maxSolutions: 1).firstSolutionNodes
    XCTAssertGreaterThan(expected, 1, "the fixture needs a real search to rate")

    let model = makeModel(defaults)
    model.load(almost)
    model.enter(solution[blank])

    let record = try XCTUnwrap(
      model.history.record(for: almost.digits),
      "the solve belongs to the puzzle, not to its completed grid")
    XCTAssertEqual(record.iterations, expected)
    XCTAssertEqual(record.difficulty, Difficulty(iterations: expected))
  }

  /// A search cut off at the time limit proves nothing about the answers it
  /// missed, so it must not describe one answer as the only one.
  func testATimedOutSearchNeverClaimsUniqueness() {
    XCTAssertEqual(
      BoardModel.solutionSummary(count: 1, limitUsed: 2, searchIncomplete: true),
      "At least one solution")
    XCTAssertEqual(
      BoardModel.solutionSummary(count: 3, limitUsed: 10, searchIncomplete: true),
      "3+ solutions")
    XCTAssertEqual(
      BoardModel.solutionSummary(count: 1, limitUsed: 2, searchIncomplete: false),
      "Unique solution")
    XCTAssertEqual(
      BoardModel.solutionSummary(count: 3, limitUsed: 10, searchIncomplete: false),
      "3 solutions")
  }

  func testErasingACompletedCellRestartsTheClock() throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let grid = try puzzle()
    let solution = try XCTUnwrap(Solver.solve(grid, maxSolutions: 1).solutions.first)
    let blank = 40
    var almost = solution
    almost[blank] = 0

    let model = makeModel(defaults)
    model.load(almost)
    model.enter(solution[blank])
    let finished = try XCTUnwrap(model.handSolveSeconds)
    XCTAssertFalse(model.isTiming)

    model.selected = blank
    model.clearSelected()
    XCTAssertFalse(model.grid.isSolved)
    XCTAssertTrue(model.isTiming, "an unfinished grid must keep timing")
    XCTAssertNil(model.handSolveSeconds, "the completion no longer stands")

    model.enter(solution[blank])
    let again = try XCTUnwrap(model.handSolveSeconds)
    XCTAssertGreaterThanOrEqual(
      again, finished, "the clock must run again instead of replaying the old time")
  }

  func testCheckAndHintNameContradictoryClues() async throws {
    let (defaults, name) = makeDefaults()
    defer { defaults.removePersistentDomain(forName: name) }
    let model = makeModel(defaults)
    model.load(try puzzle())

    // Row 1 already ends in a 2; correcting the clue before it to 2 duplicates
    // the digit in the row, so the clues contradict one another.
    model.editingGivens = true
    model.selected = 7
    model.enter(2)
    XCTAssertEqual(model.grid[7], 2)

    model.selected = 0
    model.enter(5)
    model.checkDigits()
    try await waitForAnalysis(model)
    XCTAssertTrue(model.wrongCells.isEmpty)
    XCTAssertEqual(model.statusText, "The clues contradict each other.")

    model.selected = 1
    model.hint()
    try await waitForAnalysis(model)
    XCTAssertEqual(
      model.statusText, "The clues contradict each other; no hint available.")
    XCTAssertEqual(model.grid[1], 0, "a hint must not fill a cell from dead clues")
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
      defaults: defaults, history: makeHistory(),
      corpus: Corpus(name: "Test", puzzles: [first, second, third]))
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
