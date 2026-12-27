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
  /// True while a solve is running off the main actor. Any edit, load or clear
  /// cancels it; until then the Solve control is disabled.
  public private(set) var isSolving = false
  private var solveCancellation: SolveCancellation?
  /// Upper bound passed to the engine; 2 means "stop once a second answer
  /// proves this is not unique".
  public var solutionLimit = 2
  public var sampleName: String?
  public var samples: [Sample] = []

  /// Per-puzzle history: when each corpus puzzle was opened and solved, how
  /// long the solve took and how many nodes it cost.
  public let history: CorpusHistory

  /// Where the session and the history blob are stored.
  private let defaults: UserDefaults
  /// Puzzles drawn by *New puzzle*; nil means the bundled corpus.
  private let corpus: Corpus?

  /// When the puzzle on screen was loaded, for the person's own solve time.
  private var startedAt = Date.now

  /// Which cells held a given digit when the puzzle was loaded. A digit the
  /// person types later is not a clue, even in the same cell.
  public private(set) var clues: [Bool] = Array(repeating: false, count: Grid.cellCount)

  public func isClue(_ index: Int) -> Bool {
    clues.indices.contains(index) && clues[index]
  }

  /// `defaults` and `history` are injectable so a test can use its own suite
  /// instead of the app's real state; `corpus` overrides the bundled puzzle set
  /// for a deterministic draw.
  public init(
    defaults: UserDefaults = .standard,
    history: CorpusHistory? = nil,
    corpus: Corpus? = nil
  ) {
    self.defaults = defaults
    self.history = history ?? CorpusHistory(defaults: defaults)
    self.corpus = corpus
    samples = Self.loadSamples()
    if ProcessInfo.processInfo.arguments.contains("-reset-session") {
      clearSession()
    }
    if ProcessInfo.processInfo.arguments.contains("-reset-history") {
      self.history.removeAll()
    }
    // A fixed puzzle from the command line makes the UI tests deterministic.
    if let fixed = defaults.string(forKey: "puzzle"),
      let parsed = Grid(digits: fixed)
    {
      load(parsed)
      return
    }
    if restoreSession() {
      return
    }
    loadRandomPuzzle()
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
  /// Snapshots undone since the last edit, newest last.
  private var redoTimeline: [Snapshot] = []
  private static let undoLimit = 200

  public var canUndo: Bool { !undoTimeline.isEmpty }
  public var canRedo: Bool { !redoTimeline.isEmpty }

  /// The corpus sheet, so a menu command and a panel button can both open it.
  public var browserCorpus: Corpus?

  public func openBundledCorpus() {
    browserCorpus = CorpusLibrary.bundled()
  }

  public var statusText: String {
    if isSolving { return "Solving…" }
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
    recordIfSolvedByHand()
    persist()
  }

  public func clearSelected() {
    guard let index = selected, !showsSolution, grid[index] != 0 else { return }
    pushUndo()
    grid[index] = 0
    clues[index] = false
    sampleName = nil
    invalidateSolutions()
    persist()
  }

  /// A puzzle completed by hand is a solve too: the time is how long the grid
  /// has been on screen, and the node count comes from the engine.
  private func recordIfSolvedByHand() {
    guard grid.isSolved else { return }
    let iterations = Solver.solve(grid, maxSolutions: 1).firstSolutionNodes
    history.markSolved(
      grid.digits,
      seconds: Date.now.timeIntervalSince(startedAt),
      iterations: iterations)
  }

  /// Puts the grid back the way it was before the last edit, including a Clear.
  public func undo() {
    guard let previous = undoTimeline.popLast() else { return }
    redoTimeline.append(Snapshot(grid: grid, clues: clues))
    if redoTimeline.count > Self.undoLimit {
      redoTimeline.removeFirst()
    }
    grid = previous.grid
    clues = previous.clues
    sampleName = nil
    invalidateSolutions()
    persist()
  }

  /// Replays an undone edit, until the next edit makes that history moot.
  public func redo() {
    guard let next = redoTimeline.popLast() else { return }
    undoTimeline.append(Snapshot(grid: grid, clues: clues))
    if undoTimeline.count > Self.undoLimit {
      undoTimeline.removeFirst()
    }
    grid = next.grid
    clues = next.clues
    sampleName = nil
    invalidateSolutions()
    persist()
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
    // A wipe ends whatever branch redo would have replayed, even when the grid
    // was already empty.
    redoTimeline.removeAll()
    grid.clear()
    clues = Array(repeating: false, count: Grid.cellCount)
    startedAt = .now
    selected = 0
    sampleName = nil
    resetSolutions()
    persist()
  }

  public func load(_ sample: Sample) {
    load(sample.puzzle)
    sampleName = sample.name
    persist()
  }

  /// Draws a puzzle from the injected corpus, or the bundled one. This is what
  /// the app opens with once there is no saved session.
  public func loadRandomPuzzle() {
    let available = corpus ?? Self.bundledCorpus()
    guard let available, available.count > 0 else {
      if let first = samples.first { load(first) }
      return
    }
    let index = Int.random(in: 0..<available.count)
    load(available.puzzles[index])
    sampleName = "Puzzle \(index + 1)"
    persist()
  }

  public func load(_ newGrid: Grid) {
    grid = newGrid
    clues = newGrid.cells.map { $0 != 0 }
    sampleName = nil
    selected = nil
    undoTimeline.removeAll()
    redoTimeline.removeAll()
    resetSolutions()
    startedAt = .now
    history.markLoaded(newGrid.digits)
    persist()
  }

  @discardableResult
  public func load(digits: String) -> Bool {
    guard let parsed = Grid(digits: digits) else { return false }
    load(parsed)
    return true
  }

  // MARK: Solving

  /// Solves off the main actor so the window stays responsive, and reports
  /// through `finishSolve` once the engine returns. A second tap while a solve
  /// runs is ignored; changing the puzzle cancels the first.
  public func solve() {
    guard !isSolving else { return }
    let puzzle = grid
    let limit = solutionLimit
    let cancellation = SolveCancellation()
    solveCancellation = cancellation
    isSolving = true
    status = .ready
    elapsed = 0
    Task {
      let report = await Task.detached(priority: .userInitiated) {
        Solver.solve(puzzle, maxSolutions: limit, timeLimit: 2.5, cancellation: cancellation)
      }.value
      finishSolve(report, for: puzzle, cancellation: cancellation)
    }
  }

  private func finishSolve(
    _ report: SolveReport,
    for puzzle: Grid,
    cancellation: SolveCancellation
  ) {
    // A newer solve, an edit or a load cleared the token; that result wins.
    guard solveCancellation === cancellation else { return }
    solveCancellation = nil
    isSolving = false
    guard !report.cancelled, grid == puzzle else { return }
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
      // The difficulty buckets are calibrated on the search that found the
      // first answer, so the engine reports that node count directly instead
      // of a second solve being needed to measure it.
      history.markSolved(
        grid.digits, seconds: report.elapsed, iterations: report.firstSolutionNodes)
    }
  }

  /// Stops a running solve and frees the Solve control for the next action.
  private func cancelSolve() {
    guard let cancellation = solveCancellation else { return }
    cancellation.cancel()
    solveCancellation = nil
    isSolving = false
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
    redoTimeline.removeAll()
    undoTimeline.append(Snapshot(grid: grid, clues: clues))
    if undoTimeline.count > Self.undoLimit {
      undoTimeline.removeFirst()
    }
  }

  private func invalidateSolutions() {
    resetSolutions()
  }

  private func resetSolutions() {
    cancelSolve()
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

  // MARK: Session

  private enum SessionKey {
    static let grid = "session.grid"
    static let clues = "session.clues"
    static let name = "session.name"
  }

  /// The bundled corpus is parsed once per process; 7,463 puzzles take about a
  /// tenth of a second, which is not worth paying on every draw.
  private static var cachedCorpus: Corpus?

  private static func bundledCorpus() -> Corpus? {
    if let cachedCorpus { return cachedCorpus }
    let corpus = CorpusLibrary.bundled()
    cachedCorpus = corpus
    return corpus
  }

  /// Writes the puzzle, the clue mask and the puzzle's name so a relaunch opens
  /// where the last one stopped instead of drawing a new puzzle over the work.
  private func persist() {
    defaults.set(grid.digits, forKey: SessionKey.grid)
    defaults.set(clues.map { $0 ? "1" : "0" }.joined(), forKey: SessionKey.clues)
    if let sampleName {
      defaults.set(sampleName, forKey: SessionKey.name)
    } else {
      defaults.removeObject(forKey: SessionKey.name)
    }
  }

  private func restoreSession() -> Bool {
    guard
      let digits = defaults.string(forKey: SessionKey.grid),
      let saved = Grid(digits: digits)
    else { return false }
    // Read the mask before `load`, which persists the grid with every filled
    // cell treated as a clue and would otherwise overwrite the saved mask.
    let mask = defaults.string(forKey: SessionKey.clues)
    load(saved)
    if let mask, mask.count == Grid.cellCount {
      clues = mask.map { $0 == "1" }
    }
    sampleName = defaults.string(forKey: SessionKey.name)
    persist()
    return true
  }

  private func clearSession() {
    for key in [SessionKey.grid, SessionKey.clues, SessionKey.name] {
      defaults.removeObject(forKey: key)
    }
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
