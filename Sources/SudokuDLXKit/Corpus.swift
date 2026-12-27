import Foundation

/// A set of puzzles read from a text file: one 81-digit line per puzzle, `.` or
/// `0` for a blank. `puzzle,solution` lines are accepted (only the puzzle is
/// kept) and lines starting with `#` are skipped, so a solver's results file
/// can be reopened directly.
public struct Corpus: Identifiable, Sendable {
  public let id = UUID()
  public let name: String
  public let puzzles: [Grid]
  /// The 81-digit form of each puzzle, kept once so a search does not rebuild
  /// the strings on every keystroke.
  private let digits: [String]

  public init(name: String, puzzles: [Grid]) {
    self.name = name
    self.puzzles = puzzles
    self.digits = puzzles.map(\.digits)
  }

  public init?(name: String, text: String) {
    var puzzles: [Grid] = []
    var digits: [String] = []
    puzzles.reserveCapacity(1024)
    digits.reserveCapacity(1024)
    for line in text.split(whereSeparator: \.isNewline) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
      let field = trimmed.split(separator: ",").first.map(String.init) ?? trimmed
      guard let grid = Grid(digits: field) else { continue }
      puzzles.append(grid)
      digits.append(grid.digits)
    }
    guard !puzzles.isEmpty else { return nil }
    self.name = name
    self.puzzles = puzzles
    self.digits = digits
  }

  public var count: Int { puzzles.count }

  /// Indices whose digits contain `query`, in file order. A query with no
  /// digits matches everything; digits are compared literally, so searching
  /// `000000012` finds the puzzles with that opening row.
  public func indices(matching query: String) -> [Int] {
    let needle = query.filter { $0.isNumber || $0 == "." }
    guard !needle.isEmpty else { return Array(puzzles.indices) }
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
