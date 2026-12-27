import AppKit
import Foundation
import Observation
import SudokuDLXKit

/// Everything the window shows: the grid being edited, the answers the engine
/// found, and which of the two is on screen.
@MainActor
@Observable
final class BoardModel {
  struct Sample: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let puzzle: Grid
  }

  enum Status: Equatable {
    case ready
    case solved
    case noSolution
    case contradictoryClues
    case timedOut
  }

  var grid = Grid()
  var selected: Int?
  var solutions: [Grid] = []
  var solutionIndex = 0
  var showsSolution = false
  var status: Status = .ready
  var elapsed: TimeInterval = 0
  /// Upper bound passed to the engine; 2 means "stop once a second answer
  /// proves this is not unique".
  var solutionLimit = 2
  var sampleName: String?
  var samples: [Sample] = []

  init() {
    samples = Self.loadSamples()
    if let first = samples.first {
      grid = first.puzzle
      sampleName = first.name
    }
  }

  var board: Grid {
    showsSolution && solutions.indices.contains(solutionIndex)
      ? solutions[solutionIndex] : grid
  }

  /// Cells whose digit clashes with another in its row, column or box.
  var conflicts: Set<Int> { grid.conflictingCells }

  var canStepSolutions: Bool { showsSolution && solutions.count > 1 }

  var statusText: String {
    switch status {
    case .ready:
      return grid.clueCount == 0 ? "Empty grid" : "\(grid.clueCount) clues"
    case .contradictoryClues:
      return "Contradictory clues: no solution."
    case .noSolution:
      return "No solution."
    case .timedOut:
      return "Search time limit reached."
    case .solved:
      return solvedSummary
    }
  }

  var elapsedText: String? {
    elapsed > 0 ? formatted(elapsed) : nil
  }

  // MARK: Editing

  func enter(_ value: UInt8) {
    guard let index = selected, !showsSolution else { return }
    grid[index] = value
    sampleName = nil
    invalidateSolutions()
  }

  func clearSelected() {
    guard let index = selected, !showsSolution else { return }
    grid[index] = 0
    sampleName = nil
    invalidateSolutions()
  }

  func moveSelection(row: Int, column: Int) {
    let current = selected ?? 0
    let newRow = min(8, max(0, (current / 9) + row))
    let newColumn = min(8, max(0, (current % 9) + column))
    selected = newRow * 9 + newColumn
  }

  func select(_ index: Int) {
    selected = index
  }

  func clearAll() {
    grid.clear()
    selected = 0
    sampleName = nil
    solutions = []
    showsSolution = false
    status = .ready
    elapsed = 0
  }

  func load(_ sample: Sample) {
    grid = sample.puzzle
    sampleName = sample.name
    selected = nil
    resetSolutions()
  }

  func load(digits: String) -> Bool {
    guard let parsed = Grid(digits: digits) else { return false }
    grid = parsed
    sampleName = nil
    selected = nil
    resetSolutions()
    return true
  }

  // MARK: Solving

  func solve() {
    let report = Solver.solve(grid, maxSolutions: solutionLimit, timeLimit: 2.5)
    elapsed = report.elapsed
    solutions = report.solutions
    solutionIndex = 0
    showsSolution = !report.solutions.isEmpty
    if report.contradictoryClues {
      status = .contradictoryClues
    } else if report.solutions.isEmpty {
      status = report.timedOut ? .timedOut : .noSolution
    } else {
      status = .solved
    }
  }

  func stepSolution(_ delta: Int) {
    guard !solutions.isEmpty else { return }
    let count = solutions.count
    solutionIndex = ((solutionIndex + delta) % count + count) % count
    showsSolution = true
  }

  func toggleSolutionView() {
    guard !solutions.isEmpty else { return }
    showsSolution.toggle()
  }

  // MARK: Clipboard

  func copyPuzzle() {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(board.digits, forType: .string)
  }

  @discardableResult
  func pastePuzzle() -> Bool {
    guard let text = NSPasteboard.general.string(forType: .string) else { return false }
    return load(digits: text)
  }

  // MARK: Helpers

  private func invalidateSolutions() {
    if !solutions.isEmpty || showsSolution {
      resetSolutions()
    }
    status = .ready
    elapsed = 0
  }

  private func resetSolutions() {
    solutions = []
    solutionIndex = 0
    showsSolution = false
    status = .ready
    elapsed = 0
  }

  private var solvedSummary: String {
    let limit = solutionLimit
    if solutions.count > 1 {
      let more = solutions.count >= limit ? "+" : ""
      return "\(solutions.count)\(more) solutions"
    }
    return "Unique solution"
  }

  private func formatted(_ seconds: TimeInterval) -> String {
    seconds < 0.001
      ? String(format: "%.0f µs", seconds * 1_000_000)
      : seconds < 1 ? String(format: "%.1f ms", seconds * 1000) : String(format: "%.2f s", seconds)
  }

  private static func loadSamples() -> [Sample] {
    guard
      let url = Bundle.module.url(forResource: "samples", withExtension: "txt"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return [] }
    return text.split(separator: "\n").compactMap { line in
      let parts = line.split(separator: "|", maxSplits: 1)
      guard parts.count == 2, let puzzle = Grid(digits: String(parts[1])) else { return nil }
      return Sample(name: String(parts[0]).trimmingCharacters(in: .whitespaces), puzzle: puzzle)
    }
  }
}
