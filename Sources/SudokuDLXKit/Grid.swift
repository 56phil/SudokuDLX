import Foundation

/// A 9×9 Sudoku grid. Values are 0 for a blank and 1...9 for a digit, in
/// row-major order, matching the 81-digit format the CLI project reads.
public struct Grid: Equatable, Hashable, Sendable {
  public static let side = 9
  public static let cellCount = 81

  public private(set) var cells: [UInt8]

  public init() {
    cells = Array(repeating: 0, count: Grid.cellCount)
  }

  /// Parses 81 digits, accepting `.` as a blank and ignoring surrounding
  /// whitespace. Returns nil for any other input.
  public init?(digits: String) {
    let compact = digits.filter { !$0.isWhitespace }
    guard compact.count == Grid.cellCount else { return nil }
    var values: [UInt8] = []
    values.reserveCapacity(Grid.cellCount)
    for character in compact {
      switch character {
      case "0", ".":
        values.append(0)
      case "1"..."9":
        guard let digit = character.wholeNumberValue else { return nil }
        values.append(UInt8(digit))
      default:
        return nil
      }
    }
    cells = values
  }

  /// True when this grid is complete and satisfies the row, column and box
  /// rules, so it is a solution.
  public var isSolved: Bool {
    guard !cells.contains(0) else { return false }
    return conflictingCells.isEmpty
  }

  public var clueCount: Int {
    cells.count { $0 != 0 }
  }

  public var isEmpty: Bool {
    !cells.contains { $0 != 0 }
  }

  public var digits: String {
    // 48...57 are the ASCII digits, and cells are clamped to 0...9.
    String(String.UnicodeScalarView(cells.map { UnicodeScalar(48 + $0) }))
  }

  public subscript(row: Int, column: Int) -> UInt8 {
    get { cells[row * Grid.side + column] }
    set { cells[row * Grid.side + column] = newValue > 9 ? 9 : newValue }
  }

  public subscript(index: Int) -> UInt8 {
    get { cells[index] }
    set { cells[index] = newValue > 9 ? 9 : newValue }
  }

  public mutating func clear() {
    cells = Array(repeating: 0, count: Grid.cellCount)
  }

  /// The positions whose digit repeats a value in its row, column or box.
  /// Duplicates are reported for every cell involved, so the view can mark
  /// both sides of the clash.
  public var conflictingCells: Set<Int> {
    var conflicts: Set<Int> = []
    func scan(_ indices: [[Int]]) {
      for unit in indices {
        var seen: [UInt8: Int] = [:]
        for index in unit where cells[index] != 0 {
          if let first = seen[cells[index]] {
            conflicts.insert(first)
            conflicts.insert(index)
          } else {
            seen[cells[index]] = index
          }
        }
      }
    }
    var rows: [[Int]] = []
    var columns: [[Int]] = []
    var boxes: [[Int]] = []
    for i in 0..<Grid.side {
      rows.append((0..<Grid.side).map { i * Grid.side + $0 })
      columns.append((0..<Grid.side).map { $0 * Grid.side + i })
      let top = (i / 3) * 3
      let left = (i % 3) * 3
      boxes.append(
        (0..<3).flatMap { row in
          (0..<3).map { column in (top + row) * Grid.side + left + column }
        })
    }
    scan(rows)
    scan(columns)
    scan(boxes)
    return conflicts
  }
}
