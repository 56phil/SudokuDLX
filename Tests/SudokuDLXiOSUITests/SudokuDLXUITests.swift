import XCTest

@MainActor
final class SudokuDLXUITests: XCTestCase {
  private let platinumBlonde =
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000"

  override func setUp() {
    continueAfterFailure = false
  }

  /// Launches with a fixed puzzle and a cleared session so a test starts from a
  /// known grid, and with the appearance pinned to System so it cannot inherit
  /// the dark mode another test stored.
  private func launchApp(
    puzzle: String? =
      "000000012000000003002300400001800005060070800000009000008500000900040500470006000",
    resetSession: Bool = true
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += ["-appearance", "system"]
    if resetSession {
      app.launchArguments += ["-reset-session", "-reset-history"]
    }
    if let puzzle { app.launchArguments += ["-puzzle", puzzle] }
    app.launch()
    return app
  }

  func testSampleMenuLoadsAPuzzleFromTheBundle() {
    let app = launchApp()
    app.buttons["Menu"].tap()
    app.buttons["Samples"].tap()
    app.buttons["Platinum Blonde"].tap()

    XCTAssertTrue(app.navigationBars["Platinum Blonde"].waitForExistence(timeout: 5))
    XCTAssertEqual(gridValue(in: app), platinumBlonde)
    XCTAssertTrue(app.staticTexts["21 clues"].exists)
  }

  func testNewPuzzleDrawsFromTheCorpus() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["New puzzle"].tap()

    let title = app.navigationBars.matching(
      NSPredicate(format: "identifier BEGINSWITH 'Puzzle '")
    ).firstMatch
    XCTAssertTrue(
      title.waitForExistence(timeout: 5), "a new puzzle should be named after its corpus index")
  }

  func testNumberPadEntryAndSolve() {
    let app = launchApp()

    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    // First cell of Platinum Blonde is blank; the solution there is 8.
    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["8"].tap()
    XCTAssertEqual(Array(gridValue(in: app)).first, "8")

    app.buttons["Solve"].tap()
    XCTAssertTrue(app.staticTexts["Unique solution"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.staticTexts["1 of 1"].exists)
    XCTAssertEqual(
      Array(gridValue(in: app)).first, "8", "Solve must leave the person's grid on screen")

    app.buttons["Solution"].tap()
    let answered = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "NOT (value CONTAINS '0')"), object: grid)
    XCTAssertEqual(
      XCTWaiter().wait(for: [answered], timeout: 5), .completed,
      "the solution view should show a finished grid")
  }

  func testClearEmptiesTheGrid() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Clear"].tap()

    XCTAssertTrue(app.staticTexts["Empty grid"].waitForExistence(timeout: 5))
    assertGridBecomes(String(repeating: "0", count: 81), in: app)
  }

  func testBundledCorpusLoadsAPuzzle() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()

    let row = app.buttons["corpus-row-0"]
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    let browser = XCTAttachment(screenshot: app.screenshot())
    browser.name = "corpus-browser"
    browser.lifetime = .keepAlways
    add(browser)

    row.tap()

    assertGridBecomes(
      "000000000000472603030086000605000302014863075009000001502001000093600020067238040", in: app)
  }

  /// The browser is a sheet the width of the screen. A 660-point minimum meant
  /// for the Mac window used to push the title and rows past the left edge of a
  /// phone, so the first row has to sit inside the window.
  func testBundledPuzzlesFitsTheScreen() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()

    XCTAssertTrue(app.navigationBars["Bundled puzzles"].waitForExistence(timeout: 10))
    let row = app.buttons["corpus-row-0"]
    XCTAssertTrue(row.waitForExistence(timeout: 10))

    let window = app.windows.firstMatch
    XCTAssertGreaterThanOrEqual(
      row.frame.minX, window.frame.minX - 0.5, "the first row starts left of the screen")
    XCTAssertLessThanOrEqual(
      row.frame.maxX, window.frame.maxX + 0.5, "the first row runs past the right edge")

    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "bundled-puzzles"
    shot.lifetime = .keepAlways
    add(shot)
  }

  /// The filter keeps the list to what the history says was solved or not.
  func testCorpusFilterNarrowsTheList() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()
    XCTAssertTrue(app.buttons["corpus-row-0"].waitForExistence(timeout: 10))

    app.buttons["Filter"].tap()
    app.buttons["Solved"].tap()
    XCTAssertTrue(
      app.staticTexts["0 of 7463 matching"].waitForExistence(timeout: 5),
      "nothing has been solved yet, so the solved filter should be empty")

    app.buttons["Filter"].tap()
    app.buttons["All puzzles"].tap()
    XCTAssertTrue(app.staticTexts["7463 puzzles"].waitForExistence(timeout: 5))
  }

  func testCorpusSearchNarrowsTheList() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()
    XCTAssertTrue(app.buttons["corpus-row-0"].waitForExistence(timeout: 10))

    let field = app.searchFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field on the browser")
    field.tap()
    field.typeText(
      "000000000000472603030086000605000302014863075009000001502001000093600020067238040")

    XCTAssertTrue(app.staticTexts["1 of 7463 matching"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["corpus-row-0"].exists)
    XCTAssertFalse(app.buttons["corpus-row-1"].exists)
  }

  func testUndoRestoresThePreviousEntry() {
    let app = launchApp()

    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["8"].tap()
    app.buttons["9"].tap()
    XCTAssertEqual(Array(gridValue(in: app)).first, "9")

    app.buttons["Undo"].tap()
    XCTAssertEqual(Array(gridValue(in: app)).first, "8", "one undo should step back one edit")

    app.buttons["Undo"].tap()
    XCTAssertEqual(Array(gridValue(in: app)).first, "0", "the second undo should empty the cell")
  }

  func testRedoReplaysAnUndoneEditAndStopsAtANewOne() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    let eight = "8" + platinumBlonde.dropFirst()
    let nine = "9" + platinumBlonde.dropFirst()

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["8"].tap()
    app.buttons["9"].tap()
    assertGridBecomes(String(nine), in: app)

    app.buttons["Undo"].tap()
    assertGridBecomes(String(eight), in: app)
    app.buttons["Undo"].tap()
    assertGridBecomes(platinumBlonde, in: app)

    app.buttons["Redo"].tap()
    assertGridBecomes(String(eight), in: app)
    app.buttons["Redo"].tap()
    assertGridBecomes(String(nine), in: app)

    // A fresh edit leaves nothing to redo: the branch it would have replayed is gone.
    app.buttons["5"].tap()
    assertGridBecomes("5" + platinumBlonde.dropFirst(), in: app)
    XCTAssertFalse(app.buttons["Redo"].isEnabled, "a new edit should end the redo branch")
  }

  func testUndoBringsBackAClearedGrid() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Clear"].tap()
    assertGridBecomes(String(repeating: "0", count: 81), in: app)

    app.buttons["Undo"].tap()
    assertGridBecomes(platinumBlonde, in: app, timeout: 5)
  }

  /// The canvas is a single drawing; VoiceOver can still reach every cell
  /// because each one is exposed as its own element above it.
  func testEachCellIsAnAccessibilityElement() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    let cell = app.descendants(matching: .any)["Row 1, column 1"]
    XCTAssertTrue(cell.waitForExistence(timeout: 5), "each cell should be its own element")
    XCTAssertEqual(cell.value as? String, "Empty")

    cell.tap()
    XCTAssertTrue(
      app.descendants(matching: .any)["Row 1, column 1"].isSelected,
      "activating a cell should select it")
  }

  /// A given is locked until the editor is unlocked; unlocking corrects it in
  /// place instead of turning it into an entry.
  func testGivensCanBeEditedOnlyWhenUnlocked() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    // The last cell of the first row is the given 2.
    let offset = CGVector(dx: 0.94, dy: 0.06)
    let cell = app.descendants(matching: .any)["Row 1, column 9"]
    grid.coordinate(withNormalizedOffset: offset).tap()
    app.buttons["3"].tap()
    XCTAssertEqual(cell.value as? String, "2", "a locked given must not take a digit")

    app.buttons["Menu"].tap()
    app.descendants(matching: .any)["Edit givens"].tap()

    grid.coordinate(withNormalizedOffset: offset).tap()
    app.buttons["3"].tap()
    let corrected = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "3"), object: cell)
    XCTAssertEqual(
      XCTWaiter().wait(for: [corrected], timeout: 5), .completed,
      "the given editor should replace the clue's digit")
  }

  /// The hand-solve clock is optional, and turning it back on restores it.
  func testTheTimerCanBeHidden() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    let clock = app.staticTexts.matching(
      NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9][0-9]")
    ).firstMatch
    XCTAssertTrue(clock.waitForExistence(timeout: 5), "the timer should start visible")

    app.buttons["Menu"].tap()
    app.descendants(matching: .any)["Show timer"].tap()
    let hidden = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "exists == false"), object: clock)
    XCTAssertEqual(
      XCTWaiter().wait(for: [hidden], timeout: 5), .completed,
      "turning the timer off should hide the clock")

    app.buttons["Menu"].tap()
    app.descendants(matching: .any)["Show timer"].tap()
    XCTAssertTrue(clock.waitForExistence(timeout: 5), "the choice should be reversible")
  }

  /// Finishing the last cell celebrates the solve and offers the next puzzle.
  func testCompletingAPuzzleOffersTheNextOne() {
    // The classic completed grid minus its last cell: entering 9 finishes it.
    let almost =
      "534678912672195348198342567859761423426853791713924856961537284287419635345286170"
    let app = launchApp(puzzle: almost)
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["9"].tap()
    XCTAssertTrue(app.staticTexts["Ready for another?"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["next-puzzle"].exists)

    app.buttons["next-puzzle"].tap()
    let title = app.navigationBars.matching(
      NSPredicate(format: "identifier BEGINSWITH 'Puzzle '")
    ).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5), "Next puzzle should draw from the corpus")
    XCTAssertFalse(app.staticTexts["Ready for another?"].exists)
  }

  func testHandSolveClockIsVisible() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    let clock = app.staticTexts.matching(
      NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9][0-9]")
    ).firstMatch
    XCTAssertTrue(clock.waitForExistence(timeout: 5), "a hand-solve clock should be running")
  }

  func testNotesMarkTheSelectedCell() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["Notes"].tap()
    app.buttons["3"].tap()

    let cell = app.descendants(matching: .any)["Row 1, column 1"]
    let marks = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "Empty, notes 3"), object: cell)
    XCTAssertEqual(
      XCTWaiter().wait(for: [marks], timeout: 5), .completed,
      "the cell should report its pencil mark")
  }

  func testCheckReportsAWrongDigit() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["5"].tap()
    app.buttons["Check +2s"].tap()
    XCTAssertTrue(app.staticTexts["1 wrong digit."].waitForExistence(timeout: 10))
  }

  func testHintFillsTheSelectedCell() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["Hint +2s"].tap()

    let cell = app.descendants(matching: .any)["Row 1, column 1"]
    let filled = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", "8"), object: cell)
    XCTAssertEqual(
      XCTWaiter().wait(for: [filled], timeout: 10), .completed,
      "the hint should write the answer digit into the selected cell")
  }

  func testAppearanceCanBeForcedToDark() {
    let app = launchApp()
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Dark"].tap()

    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "dark-mode"
    shot.lifetime = .keepAlways
    add(shot)

    XCTAssertTrue(
      app.descendants(matching: .any)["Sudoku grid"].exists, "the grid should survive the switch")
  }

  func testDigitColoursFollowTheirOrigin() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    // A valid typed digit, then one that repeats the 1 in the last column.
    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["8"].tap()
    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.06)).tap()
    app.buttons["1"].tap()

    let editing = XCTAttachment(screenshot: app.screenshot())
    editing.name = "digit-colours-editing"
    editing.lifetime = .keepAlways
    add(editing)

    app.buttons["Undo"].tap()
    app.buttons["Solve"].tap()
    XCTAssertTrue(app.staticTexts["Unique solution"].waitForExistence(timeout: 10))
    app.buttons["Solution"].tap()

    let solved = XCTAttachment(screenshot: app.screenshot())
    solved.name = "digit-colours-solved"
    solved.lifetime = .keepAlways
    add(solved)
  }

  /// The work has to survive a relaunch, otherwise a random puzzle at startup
  /// throws it away every time the app is opened. The explicit state waits are
  /// the point: racing `terminate()` straight into `launch()` once crashed the
  /// test runner, which took the whole suite down with it.
  func testSessionSurvivesRelaunch() {
    let app = launchApp()
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    XCTAssertTrue(grid.waitForExistence(timeout: 10))

    grid.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.06)).tap()
    app.buttons["8"].tap()
    let entered =
      "800000012000000003002300400001800005060070800000009000008500000900040500470006000"
    assertGridBecomes(entered, in: app)

    app.terminate()
    XCTAssertTrue(
      app.wait(for: .notRunning, timeout: 10),
      "the app never stopped, so the relaunch would race its own shutdown")

    let relaunched = XCUIApplication()
    relaunched.launchArguments = ["-appearance", "system"]
    relaunched.launch()
    XCTAssertTrue(
      relaunched.wait(for: .runningForeground, timeout: 15),
      "the relaunched app never reached the foreground")

    assertGridBecomes(entered, in: relaunched, timeout: 10)
  }

  /// The corpus list has to say how hard a puzzle is and whether it has been
  /// solved, which is only true once the history recorded a solve.
  func testCorpusRowShowsDifficultyAndHistory() {
    let corpusFirst =
      "000000000000472603030086000605000302014863075009000001502001000093600020067238040"
    let app = launchApp(puzzle: corpusFirst)
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Solve"].tap()
    XCTAssertTrue(app.staticTexts["Unique solution"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()
    let row = app.buttons["corpus-row-0"]
    XCTAssertTrue(row.waitForExistence(timeout: 10))

    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "corpus-history"
    shot.lifetime = .keepAlways
    add(shot)

    let label = row.label
    XCTAssertTrue(label.contains("last solved"), label)
    XCTAssertTrue(
      ["Very easy", "Easy", "Medium", "Difficult", "Very difficult"].contains {
        label.contains($0)
      },
      "row should name a difficulty: \(label)")
  }

  /// A *Solve* run records that the engine answered — a date and a node count —
  /// but never a millisecond "best" time, so the puzzle must not lead a
  /// fastest-solved sort and its row must not claim a best time. Ordering by a
  /// human time is covered by the model and corpus tests, which can record one
  /// without a fifty-tap hand solve.
  func testEngineSolveIsNotABestTime() {
    let secondPuzzle =
      "000000000002009318408300726041200580089100003500090040000060491960810035000020000"
    let app = launchApp(puzzle: secondPuzzle)
    XCTAssertTrue(app.descendants(matching: .any)["Sudoku grid"].waitForExistence(timeout: 10))

    app.buttons["Solve"].tap()
    XCTAssertTrue(app.staticTexts["Unique solution"].waitForExistence(timeout: 10))

    app.buttons["Menu"].tap()
    app.buttons["Browse bundled corpus"].tap()
    XCTAssertTrue(app.buttons["corpus-row-0"].waitForExistence(timeout: 10))

    app.buttons["Sort"].tap()
    app.buttons["Fastest solved"].tap()

    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "corpus-sorted"
    shot.lifetime = .keepAlways
    add(shot)

    let rows = app.buttons.matching(
      NSPredicate(format: "identifier BEGINSWITH 'corpus-row-'"))
    XCTAssertGreaterThan(rows.count, 2)
    XCTAssertEqual(
      rows.element(boundBy: 0).identifier, "corpus-row-0",
      "no person's time was recorded, so corpus order should hold")
    XCTAssertFalse(
      app.buttons["corpus-row-1"].label.contains("best time"),
      app.buttons["corpus-row-1"].label)

    // Reversing still turns the list end for end.
    app.buttons["Sort"].tap()
    app.buttons["Reverse order"].tap()
    XCTAssertEqual(
      rows.element(boundBy: 0).identifier, "corpus-row-7462",
      "reverse order should turn the list end for end")
  }

  private func gridValue(in app: XCUIApplication) -> String {
    app.descendants(matching: .any)["Sudoku grid"].value as? String ?? ""
  }

  /// Waits for the grid to reach `expected` instead of reading it once: loading a
  /// puzzle or undoing an edit lands a frame or two later, and a slower machine
  /// loses that race (which is how the bundled-corpus test failed in CI).
  private func assertGridBecomes(
    _ expected: String, in app: XCUIApplication, timeout: TimeInterval = 5,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let grid = app.descendants(matching: .any)["Sudoku grid"]
    let expectation = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "value == %@", expected), object: grid)
    XCTAssertEqual(
      XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
      "grid did not become \(expected), it is \(gridValue(in: app))", file: file, line: line)
  }
}
