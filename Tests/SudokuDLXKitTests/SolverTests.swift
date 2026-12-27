import SudokuDLXKit
import XCTest

final class SolverTests: XCTestCase {
  private let platinumBlonde =
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000"
  private let solvedGrid =
    "534678912672195348198342567859761423426853791713924856961537284287419635345286179"

  func testPlatinumBlondeHasOneSolution() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    let report = Solver.solve(grid, maxSolutions: 2)
    XCTAssertEqual(report.count, 1)
    XCTAssertFalse(report.timedOut)
    XCTAssertTrue(report.solutions[0].isSolved)
  }

  func testSolutionRespectsClues() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    let solution = try XCTUnwrap(Solver.solve(grid, maxSolutions: 1).solutions.first)
    for index in 0..<Grid.cellCount where grid[index] != 0 {
      XCTAssertEqual(solution[index], grid[index], "clue at \(index) changed")
    }
  }

  func testEmptyGridStopsAtTheLimit() {
    let report = Solver.solve(Grid(), maxSolutions: 3)
    XCTAssertEqual(report.count, 3)
    XCTAssertFalse(report.timedOut)
    XCTAssertTrue(report.solutions.allSatisfy(\.isSolved))
  }

  func testEmptyGridTimesOutUnderATinyLimit() {
    let report = Solver.solve(Grid(), maxSolutions: 1000, timeLimit: 0.001)
    XCTAssertTrue(report.timedOut)
  }

  /// The recorded difficulty comes from this count, so it must be the same no
  /// matter how many answers the search was allowed to find.
  func testFirstSolutionNodesAreReported() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    let report = Solver.solve(grid, maxSolutions: 2)
    XCTAssertGreaterThan(report.firstSolutionNodes, 0)
    XCTAssertLessThanOrEqual(report.firstSolutionNodes, report.iterations)
    XCTAssertEqual(
      report.firstSolutionNodes, Solver.solve(grid, maxSolutions: 1).iterations,
      "the count should not depend on the solution cap")
  }

  func testCancellationStopsTheSearch() {
    let cancellation = SolveCancellation()
    cancellation.cancel()
    let report = Solver.solve(Grid(), maxSolutions: 1000, cancellation: cancellation)
    XCTAssertTrue(report.cancelled)
    XCTAssertFalse(report.timedOut)
    XCTAssertEqual(report.count, 0)
    XCTAssertEqual(report.firstSolutionNodes, 0)
  }

  /// The thread's dancing-links matrix is reused, so a solve has to release its
  /// fixed rows before the next puzzle uses it.
  func testRepeatedSolvesLeaveNoStateBehind() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    let first = Solver.solve(grid, maxSolutions: 2)
    let empty = Solver.solve(Grid(), maxSolutions: 3)
    let again = Solver.solve(grid, maxSolutions: 2)
    XCTAssertEqual(empty.count, 3)
    XCTAssertEqual(first.solutions, again.solutions)
    XCTAssertEqual(first.firstSolutionNodes, again.firstSolutionNodes)
  }

  func testCancelledSolveLeavesNoStateBehind() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    let cancellation = SolveCancellation()
    cancellation.cancel()
    let cancelled = Solver.solve(grid, maxSolutions: 2, cancellation: cancellation)
    XCTAssertTrue(cancelled.cancelled)

    let report = Solver.solve(grid, maxSolutions: 2)
    XCTAssertEqual(report.count, 1)
    XCTAssertTrue(report.solutions[0].isSolved)
  }

  func testContradictoryCluesAreRejected() throws {
    // Two 8s in the last row.
    let grid = try XCTUnwrap(Grid(digits: String(solvedGrid.dropLast()) + "8"))
    let report = Solver.solve(grid)
    XCTAssertTrue(report.contradictoryClues)
    XCTAssertEqual(report.count, 0)
  }

  func testMalformedDigitsAreRefused() {
    XCTAssertNil(Grid(digits: "123"))
    XCTAssertNil(Grid(digits: String(repeating: "x", count: 81)))
    XCTAssertNotNil(Grid(digits: String(repeating: ".", count: 81)))
  }

  func testCompletedGridIsItsOwnSolution() throws {
    let grid = try XCTUnwrap(Grid(digits: solvedGrid))
    let report = Solver.solve(grid, maxSolutions: 2)
    XCTAssertEqual(report.solutions, [grid])
  }

  func testConflictsMarkBothSides() throws {
    var grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    // Column 8 already holds a 2 in the first row; repeating it in row 5
    // clashes with that clue.
    grid[4, 8] = 2
    XCTAssertEqual(grid.conflictingCells, [8, 44])
  }

  func testRoundTripDigits() throws {
    let grid = try XCTUnwrap(Grid(digits: platinumBlonde))
    XCTAssertEqual(grid.digits, platinumBlonde)
    XCTAssertEqual(grid.clueCount, 21)
    XCTAssertFalse(grid.isSolved)
  }
}
