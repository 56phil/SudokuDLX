import Foundation
import SudokuDLXKit

/// A whole-puzzle snapshot. A copy of 81 bytes per keystroke is cheaper to get
/// right than per-cell deltas and covers Clear as well; the clue mask, the
/// pencil marks, the puzzle's identity, its name and the clock travel with the
/// grid, so undo can bring back the puzzle a load replaced.
struct Snapshot {
  let grid: Grid
  let clues: [Bool]
  let candidates: [UInt16]
  let puzzleDigits: String
  let sampleName: String?
  let elapsed: TimeInterval
  let handSeconds: TimeInterval?
  let penalty: TimeInterval
}

/// The undo stacks, oldest first, capped so a long session does not grow
/// without bound.
struct UndoTimeline {
  private static let limit = 200

  private var undoTimeline: [Snapshot] = []
  /// Snapshots undone since the last edit, newest last.
  private var redoTimeline: [Snapshot] = []

  var canUndo: Bool { !undoTimeline.isEmpty }
  var canRedo: Bool { !redoTimeline.isEmpty }

  /// Records the state before an edit and ends whatever branch redo would have
  /// replayed.
  mutating func push(_ snapshot: Snapshot) {
    redoTimeline.removeAll()
    undoTimeline.append(snapshot)
    if undoTimeline.count > Self.limit {
      undoTimeline.removeFirst()
    }
  }

  /// Returns the state an undo goes back to, banking the current one for redo.
  mutating func popUndo(current: Snapshot) -> Snapshot? {
    guard let previous = undoTimeline.popLast() else { return nil }
    redoTimeline.append(current)
    if redoTimeline.count > Self.limit {
      redoTimeline.removeFirst()
    }
    return previous
  }

  /// Returns the state a redo replays, banking the current one for undo.
  mutating func popRedo(current: Snapshot) -> Snapshot? {
    guard let next = redoTimeline.popLast() else { return nil }
    undoTimeline.append(current)
    if undoTimeline.count > Self.limit {
      undoTimeline.removeFirst()
    }
    return next
  }

  /// Forgets both directions.
  mutating func clear() {
    undoTimeline.removeAll()
    redoTimeline.removeAll()
  }

  /// Forgets the undone snapshots, keeping the undo stack.
  mutating func clearRedo() {
    redoTimeline.removeAll()
  }
}
