import Foundation

/// A set of puzzles read from a text file: one 81-digit line per puzzle, `.` or
/// `0` for a blank. `puzzle,solution` lines are accepted (only the puzzle is
/// kept) and lines starting with `#` are skipped, so a solver's results file
/// can be reopened directly.
public struct Corpus: Identifiable, Sendable {
  public let id = UUID()
  public let name: String
  public let puzzles: [Grid]
  /// Lines that looked like entries but did not parse. Comments and blank
  /// lines are not counted; an imported file can report this to the person.
  public let skippedLines: Int
  /// The 81-digit form of each puzzle, kept once so a search does not rebuild
  /// the strings on every keystroke.
  private let digits: [String]
  /// The history key of each puzzle, kept once so a row lookup or a sort
  /// comparison does not rehash the 81-digit string.
  private let keys: [PuzzleKey]

  public init(name: String, puzzles: [Grid]) {
    self.name = name
    self.puzzles = puzzles
    self.skippedLines = 0
    let digits = puzzles.map(\.digits)
    self.digits = digits
    self.keys = digits.map(PuzzleKey.init(digits:))
  }

  public init?(name: String, text: String) {
    var puzzles: [Grid] = []
    var digits: [String] = []
    var skipped = 0
    puzzles.reserveCapacity(1024)
    digits.reserveCapacity(1024)
    for line in text.split(whereSeparator: \.isNewline) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
      let field = trimmed.split(separator: ",").first.map(String.init) ?? trimmed
      guard let grid = Grid(digits: field) else {
        skipped += 1
        continue
      }
      puzzles.append(grid)
      digits.append(grid.digits)
    }
    guard !puzzles.isEmpty else { return nil }
    self.name = name
    self.puzzles = puzzles
    self.skippedLines = skipped
    self.digits = digits
    self.keys = digits.map(PuzzleKey.init(digits:))
  }

  public var count: Int { puzzles.count }

  /// The 81-digit form of the puzzle at `index`, precomputed at init so a scan
  /// over the corpus does not rebuild the strings.
  public func puzzleDigits(at index: Int) -> String {
    digits[index]
  }

  /// The history key of the puzzle at `index`.
  public func puzzleKey(at index: Int) -> PuzzleKey {
    keys[index]
  }

  /// Indices whose digits contain `query`, in file order.
  ///
  /// Sudoku is written with `0` or `.` for a blank, so both fold to `0` before
  /// comparing, and a pasted `puzzle,solution` line is searched on its puzzle
  /// half only. Whitespace is ignored. An empty query matches everything; a
  /// query holding anything but digits and blanks — a puzzle name, say —
  /// matches nothing rather than silently returning the whole corpus.
  public func indices(matching query: String) -> [Int] {
    let firstField = query.split(separator: ",").first.map(String.init) ?? query
    let compact = firstField.filter { !$0.isWhitespace }
    guard !compact.isEmpty else { return Array(puzzles.indices) }

    var needle = ""
    needle.reserveCapacity(compact.count)
    for character in compact {
      switch character {
      case "0", ".":
        needle.append("0")
      case "1"..."9":
        needle.append(character)
      default:
        return []
      }
    }
    return digits.indices.filter { digits[$0].contains(needle) }
  }
}

/// Where corpora come from: the copy shipped inside the app, or a file the
/// person picked.
public enum CorpusLibrary {
  /// The bundled copy of the corpus from the Solve_Sudoku_with_DLX project.
  public static func bundled() -> Corpus? {
    guard
      let url = Bundle.module.url(forResource: "corpus", withExtension: "txt"),
      let text = try? String(contentsOf: url, encoding: .utf8)
    else { return nil }
    return Corpus(name: "Bundled puzzles", text: text)
  }

  /// Reads a file chosen through a file importer or open panel. The URL may be
  /// security scoped (iOS, sandboxed macOS), so access is claimed for the read.
  public static func load(contentsOf url: URL) -> Corpus? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    let name = url.deletingPathExtension().lastPathComponent
    return Corpus(name: name.isEmpty ? "Puzzles" : name, text: text)
  }
}
