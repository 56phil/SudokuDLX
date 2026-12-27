import Foundation
import Observation
import SudokuDLXKit

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Everything the window shows: the grid being edited, the answers the engine
/// found, and which of the two is on screen. Shared by the macOS and iOS apps.
@MainActor
@Observable
public final class BoardModel {
  public struct Sample: Identifiable, Sendable {
    public let id = UUID()
    public let name: String
    public let puzzle: Grid
  }

  public enum Status: Equatable {
    case ready
    case solved
    case noSolution
    case contradictoryClues
    case timedOut
  }

  public var grid = Grid()
  public var selected: Int?
  public var solutions: [Grid] = []
  public var solutionIndex = 0
  public var showsSolution = false
  public var status: Status = .ready
  public var elapsed: TimeInterval = 0
  /// Upper bound passed to the engine; 2 means "stop once a second answer
  /// proves this is not unique".
  public var solutionLimit = 2
  public var sampleName: String?
  public var samples: [Sample] = []

  /// Which cells held a given digit when the puzzle was loaded. A digit the
  /// person types later is not a clue, even in the same cell.
  public private(set) var clues: [Bool] = Array(repeating: false, count: Grid.cellCount)

  public func isClue(_ index: Int) -> Bool {
    clues.indices.contains(index) && clues[index]
  }

  public init() {
    samples = Self.loadSamples()
    if let first = samples.first {
      grid = first.puzzle
      sampleName = first.name
      clues = first.puzzle.cells.map { $0 != 0 }
    }
  }

  public var board: Grid {
    showsSolution && solutions.indices.contains(solutionIndex)
      ? solutions[solutionIndex] : grid
  }

  /// Cells whose digit clashes with another in its row, column or box.
  public var conflicts: Set<Int> { grid.conflictingCells }

  public var canStepSolutions: Bool { showsSolution && solutions.count > 1 }

  /// Whole-grid snapshots, oldest first. A copy of 81 bytes per keystroke is
  /// cheaper to get right than per-cell deltas and covers Clear as well; the
  /// clue mask travels with the grid so undo restores both.
  private struct Snapshot {
    let grid: Grid
    let clues: [Bool]
  }

  private var undoTimeline: [Snapshot] = []
  private static let undoLimit = 200

  public var canUndo: Bool { !undoTimeline.isEmpty }

  public var statusText: String {
    switch status {
    case .ready:
      let clueCount = clues.count { $0 }
      let filled = grid.cells.count { $0 != 0 }
      if filled == 0 { return "Empty grid" }
      let entered = filled - clueCount
      return entered == 0 ? "\(clueCount) clues" : "\(clueCount) clues · \(entered) entered"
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

  public var elapsedText: String? {
    elapsed > 0 ? formatted(elapsed) : nil
  }

  // MARK: Editing

  public func enter(_ value: UInt8) {
    guard let index = selected, !showsSolution, grid[index] != value else { return }
    pushUndo()
    grid[index] = value
    clues[index] = false
    sampleName = nil
    invalidateSolutions()
  }

  public func clearSelected() {
    guard let index = selected, !showsSolution, grid[index] != 0 else { return }
    pushUndo()
    grid[index] = 0
    clues[index] = false
    sampleName = nil
    invalidateSolutions()
  }

  /// Puts the grid back the way it was before the last edit, including a Clear.
  public func undo() {
    guard let previous = undoTimeline.popLast() else { return }
    grid = previous.grid
    clues = previous.clues
    sampleName = nil
    invalidateSolutions()
  }

  public func moveSelection(row: Int, column: Int) {
    let current = selected ?? 0
    let newRow = min(8, max(0, (current / 9) + row))
    let newColumn = min(8, max(0, (current % 9) + column))
    selected = newRow * 9 + newColumn
  }

  public func select(_ index: Int) {
    selected = index
  }

  public func clearAll() {
    if grid.cells.contains(where: { $0 != 0 }) {
      pushUndo()
    }
    grid.clear()
    clues = Array(repeating: false, count: Grid.cellCount)
    selected = 0
    sampleName = nil
    solutions = []
    showsSolution = false
    status = .ready
    elapsed = 0
  }

  public func load(_ sample: Sample) {
    load(sample.puzzle)
    sampleName = sample.name
  }

  public func load(_ newGrid: Grid) {
    grid = newGrid
    clues = newGrid.cells.map { $0 != 0 }
    sampleName = nil
    selected = nil
    undoTimeline.removeAll()
    resetSolutions()
  }

  @discardableResult
  public func load(digits: String) -> Bool {
    guard let parsed = Grid(digits: digits) else { return false }
    load(parsed)
    return true
  }

  // MARK: Solving

  public func solve() {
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

  public func stepSolution(_ delta: Int) {
    guard !solutions.isEmpty else { return }
    let count = solutions.count
    solutionIndex = ((solutionIndex + delta) % count + count) % count
    showsSolution = true
  }

  public func toggleSolutionView() {
    guard !solutions.isEmpty else { return }
    showsSolution.toggle()
  }

  // MARK: Clipboard

  public func copyPuzzle() {
    #if os(macOS)
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      pasteboard.setString(board.digits, forType: .string)
    #else
      UIPasteboard.general.string = board.digits
    #endif
  }

  @discardableResult
  public func pastePuzzle() -> Bool {
    #if os(macOS)
      guard let text = NSPasteboard.general.string(forType: .string) else { return false }
    #else
      guard let text = UIPasteboard.general.string else { return false }
    #endif
    return load(digits: text)
  }

  // MARK: Helpers

  private func pushUndo() {
    undoTimeline.append(Snapshot(grid: grid, clues: clues))
    if undoTimeline.count > Self.undoLimit {
      undoTimeline.removeFirst()
    }
  }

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
