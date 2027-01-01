import Foundation
import SudokuDLXKit

/// The work a relaunch has to bring back: the puzzle, the clue mask, the
/// pencil marks, the puzzle's identity and its name, plus the clock that was
/// running on it.
struct SavedSession {
  let grid: Grid
  let clues: [Bool]
  let candidates: [UInt16]
  let puzzleDigits: String
  let sampleName: String?
  let elapsed: TimeInterval
  let penalty: TimeInterval
}

/// Reads and writes the saved session and the timer setting in `UserDefaults`.
/// The format is user data written by earlier builds, so it does not change.
struct SessionStore {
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

  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  /// Whether the hand-solve clock is shown; nil when no choice was ever made.
  func loadShowsTimer() -> Bool? {
    defaults.object(forKey: SettingsKey.showsTimer) as? Bool
  }

  func saveShowsTimer(_ value: Bool) {
    defaults.set(value, forKey: SettingsKey.showsTimer)
  }

  /// The session written by the last `save`, or nil when there is no puzzle to
  /// restore. Anything that was never written, or that no longer decodes,
  /// falls back to what `load` leaves on screen: every filled cell a clue,
  /// empty notes, no name and a clock at zero.
  func load() -> SavedSession? {
    guard
      let digits = defaults.string(forKey: SessionKey.grid),
      let grid = Grid(digits: digits)
    else { return nil }
    var clues = grid.cells.map { $0 != 0 }
    if let mask = defaults.string(forKey: SessionKey.clues), mask.count == Grid.cellCount {
      clues = mask.map { $0 == "1" }
    }
    var candidates = [UInt16](repeating: 0, count: Grid.cellCount)
    if let notes = defaults.string(forKey: SessionKey.candidates),
      let restored = Self.decodeCandidates(notes)
    {
      candidates = restored
    }
    return SavedSession(
      grid: grid,
      clues: clues,
      candidates: candidates,
      puzzleDigits: defaults.string(forKey: SessionKey.puzzle) ?? grid.digits,
      sampleName: defaults.string(forKey: SessionKey.name),
      elapsed: defaults.double(forKey: SessionKey.elapsed),
      penalty: defaults.double(forKey: SessionKey.penalty))
  }

  /// Writes the puzzle, the clue mask, the pencil marks, the puzzle's identity
  /// and its name so a relaunch opens where the last one stopped instead of
  /// drawing a new puzzle over the work.
  func save(_ session: SavedSession) {
    defaults.set(session.grid.digits, forKey: SessionKey.grid)
    defaults.set(session.clues.map { $0 ? "1" : "0" }.joined(), forKey: SessionKey.clues)
    defaults.set(Self.encodeCandidates(session.candidates), forKey: SessionKey.candidates)
    defaults.set(session.puzzleDigits, forKey: SessionKey.puzzle)
    defaults.set(session.elapsed, forKey: SessionKey.elapsed)
    defaults.set(session.penalty, forKey: SessionKey.penalty)
    if let name = session.sampleName {
      defaults.set(name, forKey: SessionKey.name)
    } else {
      defaults.removeObject(forKey: SessionKey.name)
    }
  }

  /// Forgets the saved session, leaving the timer setting alone.
  func clear() {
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
}
