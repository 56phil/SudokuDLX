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
    /// The engine refused the puzzle or returned a status this build does not
    /// know, so the absence of answers says nothing about the puzzle.
    case failed
  }

  public var grid = Grid()
  /// The grid exactly as the puzzle was loaded, so a replacement can be undone
  /// and the given editor's corrections can be detected.
  public private(set) var puzzleDigits = Grid().digits
  public var selected: Int?
  public var solutions: [Grid] = []
  public var solutionIndex = 0
  /// Search nodes the last solve needed for its first answer; the corpus
  /// difficulty buckets use the same measure.
  public private(set) var solutionNodes: Int?
  public var showsSolution = false
  public var status: Status = .ready
  /// True while a solve is running off the main actor. Any edit, load or clear
  /// cancels it; until then the Solve control is disabled.
  public private(set) var isSolving = false
  private var solveCancellation: SolveCancellation?
  /// Candidate digits for empty cells: bit `value` is set when that value is a
  /// pencil mark. Values are 1...9, so nine bits are enough.
  public private(set) var candidates: [UInt16] = Array(repeating: 0, count: Grid.cellCount)
  /// When true, entering a digit toggles a pencil mark instead of the cell.
  public var notesMode = false
  /// When true the puzzle's givens can be edited: typing over a clue corrects
  /// it and it stays a clue, erasing one removes it from the puzzle. Off by
  /// default so a stray tap cannot rewrite the puzzle.
  public var editingGivens = false
  /// Whether the hand-solve clock, and its final time, are shown. Remembered
  /// across launches, unlike `editingGivens`.
  public var showsTimer: Bool {
    didSet { defaults.set(showsTimer, forKey: SettingsKey.showsTimer) }
  }
  /// Cells whose entry disagrees with the puzzle's unique solution, as of the
  /// last check. Any edit clears them.
  public private(set) var wrongCells: Set<Int> = []
  /// True while a check or hint is consulting the engine.
  public private(set) var isChecking = false
  private var analysisCancellation: SolveCancellation?
  private var checkSummary: String?
  /// Upper bound passed to the engine; 2 means "stop once a second answer
  /// proves this is not unique".
  public var solutionLimit = 2
  /// The cap that produced `solutions`, kept so a later change to the picker
  /// cannot rewrite what the search proved. The labels read this.
  public private(set) var solutionLimitUsed: Int?
  /// True when the last solve stopped at its time limit, so its answers are
  /// partial: one answer proves nothing about uniqueness and a count below the
  /// cap is not a total.
  public private(set) var solutionSearchIncomplete = false
  /// True when the search stopped at its cap, so more answers may exist. Set
  /// from the solve that produced `solutions`, not from the current picker.
  public var hasMoreSolutions: Bool {
    guard !solutions.isEmpty, let used = solutionLimitUsed else { return false }
    return solutions.count >= used || solutionSearchIncomplete
  }
  public var sampleName: String?
  public var samples: [Sample] = []

  /// Per-puzzle history: when each corpus puzzle was opened and solved, how
  /// long the solve took and how many nodes it cost.
  public let history: CorpusHistory

  /// Where the session and the history blob are stored.
  private let defaults: UserDefaults
  /// Puzzles drawn by *New puzzle*; nil means the bundled corpus.
  private let corpus: Corpus?

  /// Seconds the hand-solve clock has banked across pauses and relaunches.
  private var bankedTime: TimeInterval = 0
  /// When the current running stretch began; nil while the clock is paused or
  /// the puzzle on screen is finished.
  private var runningSince: Date?
  /// The final hand-solve time, once the grid was completed by hand.
  public private(set) var handSolveSeconds: TimeInterval?

  /// How much of the clock so far came from hints and checks, in seconds. It
  /// rides along in the timer label so the help is visible after the fact.
  public private(set) var helpPenaltySeconds: TimeInterval = 0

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
    self.history =
      history
      ?? CorpusHistory(
        directory: CorpusHistory.defaultDirectory(), legacyDefaults: defaults)
    self.corpus = corpus
    showsTimer = defaults.object(forKey: SettingsKey.showsTimer) as? Bool ?? true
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

  /// True when the grid holds work a puzzle swap would discard: typed digits,
  /// pencil marks, or corrections made with the given editor.
  public var hasWork: Bool {
    grid.digits != puzzleDigits || candidates.contains { $0 != 0 }
  }

  /// True when the person finished the puzzle themselves.
  public var isCompleteByHand: Bool {
    grid.isSolved && handSolveSeconds != nil && !showsSolution
  }

  /// Whether Check can run: not during a solve, a check, or while an answer is
  /// on screen.
  public var canCheck: Bool { !isSolving && !isChecking && !showsSolution }

  /// Whether Hint has somewhere to write: an empty cell is selected.
  public var canHint: Bool {
    guard !isSolving, !isChecking, !showsSolution, let index = selected else { return false }
    return grid[index] == 0
  }

  /// Whole-puzzle snapshots, oldest first. A copy of 81 bytes per keystroke is
  /// cheaper to get right than per-cell deltas and covers Clear as well; the
  /// clue mask, the pencil marks, the puzzle's identity, its name and the clock
  /// travel with the grid, so undo can bring back the puzzle a load replaced.
  private struct Snapshot {
    let grid: Grid
    let clues: [Bool]
    let candidates: [UInt16]
    let puzzleDigits: String
    let sampleName: String?
    let elapsed: TimeInterval
    let handSeconds: TimeInterval?
    let penalty: TimeInterval
  }

  private var undoTimeline: [Snapshot] = []
  /// Snapshots undone since the last edit, newest last.
  private var redoTimeline: [Snapshot] = []
  private static let undoLimit = 200

  public var canUndo: Bool { !undoTimeline.isEmpty }
  public var canRedo: Bool { !redoTimeline.isEmpty }

  /// The corpus sheet, so a menu command and a panel button can both open it.
  public var browserCorpus: Corpus?
  /// Why the last puzzles file could not be opened, for the views to report.
  public var importFailure: String?

  public func openBundledCorpus() {
    browserCorpus = Self.bundledCorpus()
  }

  /// Opens a puzzles file through the model so a failure is reportable. A file
  /// that parses at all opens, even when some of its lines were skipped.
  public func importCorpus(from url: URL) {
    importFailure = nil
    guard let corpus = CorpusLibrary.load(contentsOf: url) else {
      importFailure = "No puzzles were found in \(url.lastPathComponent)."
      return
    }
    browserCorpus = corpus
  }

  /// A message the views hand to the screen reader. The id makes an identical
  /// message twice a distinct value, so a second check still announces.
  public struct Announcement: Equatable, Sendable {
    public let id: Int
    public let text: String
  }

  public private(set) var announcement: Announcement?
  private var announcementCount = 0

  private func announce(_ text: String) {
    announcementCount += 1
    announcement = Announcement(id: announcementCount, text: text)
  }

  public var statusText: String {
    if isSolving { return "Solving…" }
    if isChecking { return "Checking…" }
    if let checkSummary { return checkSummary }
    switch status {
    case .ready:
      if grid.isSolved {
        if let seconds = handSolveSeconds {
          return showsTimer ? "Solved in \(Self.clock(seconds))" : "Solved"
        }
        return "Grid complete."
      }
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
    case .failed:
      return "The solver failed; no answer was read."
    case .solved:
      return solvedSummary
    }
  }

  /// A player-facing summary of the last solve: the difficulty bucket and the
  /// search size, instead of the engine's microsecond timing.
  public var solveDetailText: String? {
    guard !solutions.isEmpty, let nodes = solutionNodes else { return nil }
    return "\(Difficulty(iterations: nodes).title) · \(nodes) nodes"
  }

  /// Whether the hand-solve clock is running. It stops when the grid is
  /// finished and while the app is in the background.
  public var isTiming: Bool { runningSince != nil }

  /// How long the puzzle has been on screen, excluding paused stretches and
  /// the time the app spent closed. The view calls this from a `TimelineView`,
  /// which supplies the ticking date.
  public func handSolveTime(at date: Date = .now) -> TimeInterval {
    let running = runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0
    return bankedTime + running
  }

  /// Stops the hand-solve clock and banks the time so far, so a night in the
  /// background does not count. Called when the app leaves the foreground.
  public func pauseHandTimer() {
    history.flush()
    guard runningSince != nil else { return }
    bankedTime = handSolveTime()
    runningSince = nil
    persist()
  }

  /// Restarts the clock on a puzzle that still needs work.
  public func resumeHandTimer() {
    guard runningSince == nil, !grid.isSolved else { return }
    runningSince = .now
  }

  /// An edit that takes a finished grid back to unfinished restarts the clock,
  /// keeping the banked time and withdrawing the recorded completion.
  private func resumeClockIfUnsolved() {
    guard !grid.isSolved, runningSince == nil else { return }
    handSolveSeconds = nil
    runningSince = .now
  }

  /// What one hint or check costs the hand-solve clock.
  public static let helpPenalty: TimeInterval = 2

  /// The per-use cost as it reads on a button: `+2s`.
  public static var helpPenaltyText: String { "+\(Int(helpPenalty))s" }

  /// Charges a hint or check to the clock. The time joins the banked total, so
  /// it counts while the clock runs, survives a pause and a relaunch through
  /// `persist()`, and is part of any undo snapshot taken afterwards. A finished
  /// grid keeps its recorded time: there is nothing left to penalise.
  private func chargeHelpPenalty() {
    guard !grid.isSolved else { return }
    bankedTime += Self.helpPenalty
    helpPenaltySeconds += Self.helpPenalty
    persist()
  }

  /// The clock label: the elapsed time, with the help taken so far appended
  /// once there is any, so a two-second charge is not just a jump in a digit.
  public func handSolveLabel(at date: Date = .now) -> String {
    let clock = Self.clock(handSolveTime(at: date))
    guard helpPenaltySeconds > 0 else { return clock }
    return "\(clock) · +\(Int(helpPenaltySeconds))s"
  }

  private static func clock(_ seconds: TimeInterval) -> String {
    let total = Int(seconds)
    return String(format: "%d:%02d", total / 60, total % 60)
  }

  // MARK: Editing

  public func enter(_ value: UInt8) {
    guard (1...9).contains(value), let index = selected, !showsSolution else { return }
    if notesMode {
      toggleNote(value)
      return
    }
    // A clue belongs to the puzzle, not the person: typing over it would change
    // the puzzle out from under Check and Hint. The given editor lifts that.
    guard editingGivens || !isClue(index) else { return }
    guard grid[index] != value else { return }
    let given = editingGivens && isClue(index)
    pushUndo()
    grid[index] = value
    candidates[index] = 0
    clues[index] = given
    // A corrected clue is the puzzle now, so the identity the session, the
    // undo timeline and `hasWork` compare against has to follow it.
    if given { puzzleDigits = gridWithCluesOnly().digits }
    sampleName = nil
    invalidateSolutions()
    recordIfSolvedByHand()
    persist()
  }

  /// Toggles one pencil mark in the selected empty cell. The mark is not a
  /// value, so the grid stays unsolved and the clock keeps running.
  public func toggleNote(_ value: UInt8) {
    guard (1...9).contains(value), let index = selected, !showsSolution,
      grid[index] == 0
    else { return }
    pushUndo()
    candidates[index] ^= (1 << value)
    sampleName = nil
    invalidateSolutions()
    persist()
  }

  public func hasCandidate(_ value: UInt8, at index: Int) -> Bool {
    guard (1...9).contains(value), candidates.indices.contains(index) else { return false }
    return candidates[index] & (1 << value) != 0
  }

  public func clearSelected() {
    guard let index = selected, !showsSolution else { return }
    if grid[index] == 0 {
      // On an empty cell the same key clears its pencil marks.
      guard candidates[index] != 0 else { return }
      pushUndo()
      candidates[index] = 0
      sampleName = nil
      invalidateSolutions()
      persist()
      return
    }
    let wasClue = isClue(index)
    guard editingGivens || !wasClue else { return }
    pushUndo()
    grid[index] = 0
    clues[index] = false
    // Removing a clue changes the puzzle, not just the entries.
    if wasClue { puzzleDigits = gridWithCluesOnly().digits }
    resumeClockIfUnsolved()
    sampleName = nil
    invalidateSolutions()
    persist()
  }

  /// A puzzle completed by hand is a solve too: the time is how long the clock
  /// ran, and the node count comes from solving the puzzle's clues. Solving
  /// the finished grid instead would visit a single node and rate every
  /// hand-solved puzzle "very easy". The record is keyed by the puzzle's
  /// clues, the same key the corpus browser reads. The rating is a short,
  /// capped search: a puzzle that needs longer simply has no count yet, and the
  /// browser fills that in when it is asked for.
  private func recordIfSolvedByHand() {
    guard grid.isSolved else { return }
    let seconds = handSolveTime()
    bankedTime = seconds
    runningSince = nil
    handSolveSeconds = seconds
    announce(showsTimer ? "Solved in \(Self.clock(seconds))" : "Solved")
    let clueGrid = gridWithCluesOnly()
    // A grid typed from scratch has no clues, so there is no puzzle to rate
    // and no identity worth storing the time under.
    guard clueGrid.clueCount > 0 else { return }
    let report = Solver.solve(clueGrid, maxSolutions: 1, timeLimit: 0.25)
    let iterations = report.firstSolutionNodes > 0 ? report.firstSolutionNodes : nil
    history.markSolved(clueGrid.digits, seconds: seconds, iterations: iterations)
  }

  /// Puts the puzzle back the way it was before the last edit, including a
  /// Clear and the load that replaced a different puzzle.
  public func undo() {
    guard let previous = undoTimeline.popLast() else { return }
    redoTimeline.append(makeSnapshot())
    if redoTimeline.count > Self.undoLimit {
      redoTimeline.removeFirst()
    }
    restore(previous)
    persist()
  }

  /// Replays an undone edit, until the next edit makes that history moot.
  public func redo() {
    guard let next = redoTimeline.popLast() else { return }
    undoTimeline.append(makeSnapshot())
    if undoTimeline.count > Self.undoLimit {
      undoTimeline.removeFirst()
    }
    restore(next)
    persist()
  }

  public func moveSelection(row: Int, column: Int) {
    guard let current = selected else {
      selected = 0
      return
    }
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
    candidates = Array(repeating: 0, count: Grid.cellCount)
    puzzleDigits = grid.digits
    bankedTime = 0
    handSolveSeconds = nil
    helpPenaltySeconds = 0
    runningSince = .now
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
  /// the app opens with once there is no saved session. The puzzle on screen is
  /// excluded, and puzzles that have never been opened are preferred.
  public func loadRandomPuzzle() {
    let available = corpus ?? Self.bundledCorpus()
    guard let available, available.count > 0 else {
      if let first = samples.first { load(first) }
      return
    }

    let current = grid.digits
    var unplayed: [Int] = []
    var played: [Int] = []
    for index in available.puzzles.indices {
      guard available.puzzleDigits(at: index) != current else { continue }
      if history.record(for: available.puzzleKey(at: index))?.lastLoaded == nil {
        unplayed.append(index)
      } else {
        played.append(index)
      }
    }
    let pool = unplayed.isEmpty ? played : unplayed
    guard let index = pool.randomElement() else { return }
    load(available.puzzles[index])
    sampleName = "Puzzle \(index + 1)"
    persist()
  }

  public func load(_ newGrid: Grid) {
    // A puzzle swap discards whatever was typed; keep it in the undo timeline
    // so the previous puzzle, with its notes and its clock, can come back.
    if hasWork {
      pushUndo()
    } else {
      undoTimeline.removeAll()
      redoTimeline.removeAll()
    }
    grid = newGrid
    clues = newGrid.cells.map { $0 != 0 }
    candidates = Array(repeating: 0, count: Grid.cellCount)
    puzzleDigits = newGrid.digits
    sampleName = nil
    // Land on the first empty cell: without a selection the number pad is
    // enabled with nowhere to type, so every tap is a silent no-op.
    selected = newGrid.cells.firstIndex { $0 == 0 }
    resetSolutions()
    bankedTime = 0
    handSolveSeconds = nil
    helpPenaltySeconds = 0
    runningSince = newGrid.isSolved ? nil : .now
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
    cancelCheck()
    let puzzle = grid
    let limit = solutionLimit
    let cancellation = SolveCancellation()
    solveCancellation = cancellation
    isSolving = true
    status = .ready
    Task {
      let report = await Task.detached(priority: .userInitiated) {
        Solver.solve(puzzle, maxSolutions: limit, timeLimit: 2.5, cancellation: cancellation)
      }.value
      finishSolve(report, for: puzzle, cancellation: cancellation, limit: limit)
    }
  }

  private func finishSolve(
    _ report: SolveReport,
    for puzzle: Grid,
    cancellation: SolveCancellation,
    limit: Int
  ) {
    // A newer solve, an edit or a load cleared the token; that result wins.
    guard solveCancellation === cancellation else { return }
    solveCancellation = nil
    isSolving = false
    guard !report.cancelled, grid == puzzle else { return }
    guard report.failure == nil else {
      solutionNodes = nil
      solutions = []
      solutionIndex = 0
      solutionLimitUsed = nil
      solutionSearchIncomplete = false
      showsSolution = false
      status = .failed
      announce("The solver failed; no answer was read.")
      return
    }
    solutionNodes = report.firstSolutionNodes
    solutions = report.solutions
    solutionIndex = 0
    solutionLimitUsed = report.solutions.isEmpty ? nil : limit
    solutionSearchIncomplete = !report.solutions.isEmpty && report.timedOut
    // Do not swap the board out from under the person: the answer is one tap
    // away through the solution controls.
    showsSolution = false
    if report.contradictoryClues {
      status = .contradictoryClues
      announce("Contradictory clues: no solution.")
    } else if report.solutions.isEmpty {
      status = report.timedOut ? .timedOut : .noSolution
      announce(report.timedOut ? "Search time limit reached." : "No solution.")
    } else {
      status = .solved
      // The difficulty buckets are calibrated on the search that found the
      // first answer, so the engine reports that node count directly instead
      // of a second solve being needed to measure it. Its time is recorded
      // beside the person's best, never in place of it.
      history.markSolvedByEngine(
        grid.digits, seconds: report.elapsed, iterations: report.firstSolutionNodes)
      announce(solvedSummary)
    }
  }

  /// Stops a running solve and frees the Solve control for the next action.
  private func cancelSolve() {
    guard let cancellation = solveCancellation else { return }
    cancellation.cancel()
    solveCancellation = nil
    isSolving = false
  }

  // MARK: Checking and hints

  /// Compares every entered digit with the puzzle's solution and marks the ones
  /// that disagree. The clue-only grid is solved off the main actor; a puzzle
  /// with several solutions is reported rather than picked from. A check that
  /// reaches an answer costs `helpPenalty` on the clock.
  public func checkDigits() {
    guard !isSolving, !isChecking else { return }
    let entered = grid.cells.indices.filter { !clues[$0] && grid[$0] != 0 }
    guard !entered.isEmpty else {
      wrongCells = []
      setCheckSummary("No digits entered yet.")
      return
    }

    let clueGrid = gridWithCluesOnly()
    let cancellation = SolveCancellation()
    analysisCancellation = cancellation
    isChecking = true
    checkSummary = nil
    Task {
      let report = await Task.detached(priority: .userInitiated) {
        Solver.solve(clueGrid, maxSolutions: 2, timeLimit: 2.5, cancellation: cancellation)
      }.value
      finishCheck(report, entered: entered, cancellation: cancellation)
    }
  }

  private func finishCheck(
    _ report: SolveReport,
    entered: [Int],
    cancellation: SolveCancellation
  ) {
    guard analysisCancellation === cancellation else { return }
    analysisCancellation = nil
    isChecking = false
    guard !report.cancelled else { return }
    chargeHelpPenalty()
    if report.failure != nil {
      wrongCells = []
      setCheckSummary("The solver failed; nothing to check against.")
      return
    }
    if report.contradictoryClues {
      wrongCells = []
      setCheckSummary("The clues contradict each other.")
      return
    }
    if report.timedOut {
      // A partial search cannot prove uniqueness or judge a digit, so guessing
      // from the answers it found would mark correct digits as wrong.
      wrongCells = []
      setCheckSummary("Search time limit reached; nothing to check against.")
      return
    }

    if report.solutions.count > 1 {
      wrongCells = []
      setCheckSummary("Several solutions; nothing to check against.")
      return
    }
    guard let solution = report.solutions.first else {
      wrongCells = []
      setCheckSummary("No solution for these clues.")
      return
    }

    var wrong: Set<Int> = []
    for index in entered where grid[index] != solution[index] {
      wrong.insert(index)
    }
    wrongCells = wrong
    if wrong.isEmpty {
      setCheckSummary("All entered digits are correct.")
    } else {
      setCheckSummary(wrong.count == 1 ? "1 wrong digit." : "\(wrong.count) wrong digits.")
    }
  }

  /// Sets a check or hint outcome and hands the same text to the screen
  /// reader; only these outcomes and solve results are announced, not the
  /// per-keystroke clue counts.
  private func setCheckSummary(_ text: String) {
    checkSummary = text
    announce(text)
  }

  /// Fills the selected empty cell with one solution digit, as an undoable
  /// edit. It is entered by you, so it keeps the ordinary digit colour. A hint
  /// that fills the cell costs `helpPenalty` on the clock; a refused one is free.
  public func hint() {
    guard !isSolving, !isChecking, !showsSolution,
      let index = selected, grid[index] == 0
    else { return }

    let puzzle = grid
    let clueGrid = gridWithCluesOnly()
    let cancellation = SolveCancellation()
    analysisCancellation = cancellation
    isChecking = true
    checkSummary = nil
    Task {
      let report = await Task.detached(priority: .userInitiated) {
        Solver.solve(clueGrid, maxSolutions: 1, timeLimit: 2.5, cancellation: cancellation)
      }.value
      finishHint(report, for: puzzle, index: index, cancellation: cancellation)
    }
  }

  private func finishHint(
    _ report: SolveReport,
    for puzzle: Grid,
    index: Int,
    cancellation: SolveCancellation
  ) {
    guard analysisCancellation === cancellation else { return }
    analysisCancellation = nil
    isChecking = false
    guard !report.cancelled, grid == puzzle, grid[index] == 0 else { return }
    if report.failure != nil {
      setCheckSummary("The solver failed; no hint available.")
      return
    }
    if report.contradictoryClues {
      setCheckSummary("The clues contradict each other; no hint available.")
      return
    }
    guard let solution = report.solutions.first else {
      setCheckSummary(
        report.timedOut
          ? "Search time limit reached; no hint available."
          : "No solution for these clues; no hint available.")
      return
    }
    chargeHelpPenalty()
    pushUndo()
    grid[index] = solution[index]
    candidates[index] = 0
    clues[index] = false
    sampleName = nil
    announce("Hint: \(solution[index]) in row \(index / 9 + 1), column \(index % 9 + 1).")
    invalidateSolutions()
    recordIfSolvedByHand()
    persist()
  }

  /// The grid with every entered digit removed, leaving only its clues.
  private func gridWithCluesOnly() -> Grid {
    var clueGrid = grid
    for index in 0..<Grid.cellCount where !clues[index] {
      clueGrid[index] = 0
    }
    return clueGrid
  }

  private func cancelCheck() {
    analysisCancellation?.cancel()
    analysisCancellation = nil
    isChecking = false
    wrongCells = []
    checkSummary = nil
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
      pasteboard.setString(grid.digits, forType: .string)
    #else
      UIPasteboard.general.string = grid.digits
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
    undoTimeline.append(makeSnapshot())
    if undoTimeline.count > Self.undoLimit {
      undoTimeline.removeFirst()
    }
  }

  private func makeSnapshot() -> Snapshot {
    Snapshot(
      grid: grid,
      clues: clues,
      candidates: candidates,
      puzzleDigits: puzzleDigits,
      sampleName: sampleName,
      elapsed: handSolveTime(),
      handSeconds: handSolveSeconds,
      penalty: helpPenaltySeconds)
  }

  /// Restores a snapshot, including the puzzle's identity and its clock. Undo
  /// always happens in the foreground, so an unfinished puzzle resumes timing.
  private func restore(_ snapshot: Snapshot) {
    grid = snapshot.grid
    clues = snapshot.clues
    candidates = snapshot.candidates
    puzzleDigits = snapshot.puzzleDigits
    sampleName = snapshot.sampleName
    bankedTime = snapshot.elapsed
    handSolveSeconds = snapshot.handSeconds
    helpPenaltySeconds = snapshot.penalty
    runningSince = snapshot.grid.isSolved ? nil : .now
    invalidateSolutions()
  }

  private func invalidateSolutions() {
    resetSolutions()
  }

  private func resetSolutions() {
    cancelSolve()
    cancelCheck()
    solutions = []
    solutionIndex = 0
    solutionNodes = nil
    solutionLimitUsed = nil
    solutionSearchIncomplete = false
    showsSolution = false
    status = .ready
  }

  private var solvedSummary: String {
    Self.solutionSummary(
      count: solutions.count, limitUsed: solutionLimitUsed,
      searchIncomplete: solutionSearchIncomplete)
  }

  /// The label for a finished search. A cap of one cannot tell one answer from
  /// many, and a search that hit its time limit proves nothing about the
  /// answers it missed, so uniqueness is only claimed by a completed search
  /// that stopped short of its cap.
  static func solutionSummary(count: Int, limitUsed: Int?, searchIncomplete: Bool) -> String {
    guard count > 0 else { return "No solutions" }
    let mayHaveMore = searchIncomplete || (limitUsed.map { count >= $0 } ?? false)
    if count == 1 { return mayHaveMore ? "At least one solution" : "Unique solution" }
    return "\(count)\(mayHaveMore ? "+" : "") solutions"
  }

  // MARK: Session

  private enum SettingsKey {
    static let showsTimer = "ui.showsTimer"
  }

  private enum SessionKey {
    static let grid = "session.grid"
    static let clues = "session.clues"
    static let candidates = "session.candidates"
    static let puzzle = "session.puzzle"
    static let name = "session.name"
    static let elapsed = "session.elapsed"
    static let penalty = "session.penalty"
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

  /// Writes the puzzle, the clue mask, the pencil marks, the puzzle's identity
  /// and its name so a relaunch opens where the last one stopped instead of
  /// drawing a new puzzle over the work.
  private func persist() {
    defaults.set(grid.digits, forKey: SessionKey.grid)
    defaults.set(clues.map { $0 ? "1" : "0" }.joined(), forKey: SessionKey.clues)
    defaults.set(Self.encodeCandidates(candidates), forKey: SessionKey.candidates)
    defaults.set(puzzleDigits, forKey: SessionKey.puzzle)
    defaults.set(handSolveTime(), forKey: SessionKey.elapsed)
    defaults.set(helpPenaltySeconds, forKey: SessionKey.penalty)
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
    // Read the mask, notes, name and clock before `load`, which persists the
    // grid with every filled cell treated as a clue, empty notes, no name and a
    // clock at zero, overwriting all of them.
    let mask = defaults.string(forKey: SessionKey.clues)
    let notes = defaults.string(forKey: SessionKey.candidates)
    let puzzle = defaults.string(forKey: SessionKey.puzzle)
    let name = defaults.string(forKey: SessionKey.name)
    let elapsed = defaults.double(forKey: SessionKey.elapsed)
    let penalty = defaults.double(forKey: SessionKey.penalty)
    load(saved)
    if let puzzle { puzzleDigits = puzzle }
    if let mask, mask.count == Grid.cellCount {
      clues = mask.map { $0 == "1" }
    }
    if let notes, let restored = Self.decodeCandidates(notes) {
      candidates = restored
    }
    sampleName = name
    // `load` starts the clock at zero; the puzzle was already under way, so
    // resume from the banked time instead of counting from nothing.
    bankedTime = elapsed
    helpPenaltySeconds = penalty
    if saved.isSolved {
      runningSince = nil
      handSolveSeconds = elapsed > 0 ? elapsed : nil
    }
    persist()
    return true
  }

  private func clearSession() {
    for key in [
      SessionKey.grid, SessionKey.clues, SessionKey.candidates, SessionKey.puzzle,
      SessionKey.name, SessionKey.elapsed, SessionKey.penalty,
    ] {
      defaults.removeObject(forKey: key)
    }
  }

  /// Nine notes fit in nine bits, so each cell is written as three hex digits.
  private static func encodeCandidates(_ values: [UInt16]) -> String {
    var encoded = ""
    encoded.reserveCapacity(Grid.cellCount * 3)
    for mask in values {
      let hex = String(mask, radix: 16)
      encoded.append(String(repeating: "0", count: max(0, 3 - hex.count)))
      encoded.append(hex)
    }
    return encoded
  }

  private static func decodeCandidates(_ text: String) -> [UInt16]? {
    guard text.count == Grid.cellCount * 3 else { return nil }
    var values: [UInt16] = []
    values.reserveCapacity(Grid.cellCount)
    var start = text.startIndex
    for _ in 0..<Grid.cellCount {
      let end = text.index(start, offsetBy: 3)
      guard let value = UInt16(text[start..<end], radix: 16) else { return nil }
      values.append(value)
      start = end
    }
    return values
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
