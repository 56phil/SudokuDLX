import SudokuDLXKit
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// The grid itself, drawn on a canvas so the box rules and the outer frame are
/// a single crisp path rather than stacked borders.
public struct BoardView: View {
  @Bindable private var model: BoardModel
  @FocusState private var isFocused: Bool
  @Environment(\.colorScheme) private var colorScheme

  /// Scales the digits with the system text size instead of ignoring it, as a
  /// canvas would by default. Capped in `draw` so a digit cannot touch a rule.
  @ScaledMetric(relativeTo: .body) private var digitScale: CGFloat = 1

  private let boxLine: CGFloat = 2.5
  private let thinLine: CGFloat = 0.75

  public init(model: BoardModel) {
    self.model = model
  }

  public var body: some View {
    GeometryReader { proxy in
      let side = min(proxy.size.width, proxy.size.height)
      ZStack {
        Canvas { context, size in
          draw(&context, size: size)
        }
        .accessibilityElement()
        .accessibilityLabel("Sudoku grid")
        .accessibilityValue(model.board.digits)
        .contentShape(Rectangle())
        .onTapGesture { location in
          select(at: location, side: side)
        }
        cellAccessibility(side: side)
      }
      .frame(width: side, height: side)
      .background(Self.boardBackground)
      .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.18)))
      .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
    }
    .aspectRatio(1, contentMode: .fit)
    .focusable()
    .focusEffectDisabled()
    .focused($isFocused)
    .onAppear { isFocused = true }
    .onKeyPress { press in handle(press) }
  }

  /// One accessibility element per cell, laid over the canvas but never
  /// intercepting touches. VoiceOver can read the board cell by cell and
  /// double-tap a cell to select it, then use the number pad or keyboard.
  private func cellAccessibility(side: CGFloat) -> some View {
    VStack(spacing: 0) {
      ForEach(0..<Grid.side, id: \.self) { row in
        HStack(spacing: 0) {
          ForEach(0..<Grid.side, id: \.self) { column in
            let index = row * Grid.side + column
            Color.clear
              .frame(width: side / 9, height: side / 9)
              .accessibilityElement()
              .accessibilityLabel("Row \(row + 1), column \(column + 1)")
              .accessibilityValue(cellValue(index))
              .accessibilityHint(cellHint(index))
              .accessibilityAddTraits(
                index == model.selected ? [.isButton, .isSelected] : .isButton
              )
              .accessibilityAction { model.select(index) }
          }
        }
      }
    }
    .allowsHitTesting(false)
  }

  private func cellValue(_ index: Int) -> String {
    let value = model.board[index]
    if value != 0 { return String(value) }
    let notes = (1...9).filter { model.hasCandidate(UInt8($0), at: index) }
    return notes.isEmpty ? "Empty" : "Empty, notes \(notes.map(String.init).joined(separator: " "))"
  }

  private func cellHint(_ index: Int) -> String {
    if model.showsSolution { return "Solution" }
    if model.isClue(index) { return "Clue" }
    return model.grid[index] == 0 ? "" : "Entered"
  }

  /// The board sits on the window's own surface: the text background on macOS,
  /// a grouped cell on iOS.
  private static var boardBackground: Color {
    #if os(macOS)
      Color(nsColor: .textBackgroundColor)
    #else
      Color(uiColor: .secondarySystemGroupedBackground)
    #endif
  }

  // MARK: Drawing

  private func draw(_ context: inout GraphicsContext, size: CGSize) {
    let cell = min(size.width, size.height) / 9
    let board = model.board
    let selected = model.selected
    let conflicts = model.conflicts
    let wrong = model.wrongCells
    let selectedValue = selected.map { model.grid[$0] } ?? 0

    for index in 0..<Grid.cellCount {
      let rect = self.rect(for: index, cell: cell)
      if let fill = background(
        index: index,
        selected: selected,
        value: selectedValue,
        conflicts: conflicts,
        wrong: wrong,
        cell: model.grid[index]
      ) {
        context.fill(Path(rect), with: .color(fill))
      }
    }

    var thin = Path()
    var thick = Path()
    for i in 0...9 {
      let offset = CGFloat(i) * cell
      let isBoxLine = i % 3 == 0
      if isBoxLine {
        thick.move(to: CGPoint(x: offset, y: 0))
        thick.addLine(to: CGPoint(x: offset, y: cell * 9))
        thick.move(to: CGPoint(x: 0, y: offset))
        thick.addLine(to: CGPoint(x: cell * 9, y: offset))
      } else {
        thin.move(to: CGPoint(x: offset, y: 0))
        thin.addLine(to: CGPoint(x: offset, y: cell * 9))
        thin.move(to: CGPoint(x: 0, y: offset))
        thin.addLine(to: CGPoint(x: cell * 9, y: offset))
      }
    }
    context.stroke(thin, with: .color(.primary.opacity(0.22)), lineWidth: thinLine)
    context.stroke(thick, with: .color(.primary.opacity(0.75)), lineWidth: boxLine)

    let digitSize = min(cell * 0.6 * digitScale, cell * 0.86)
    let noteSize = min(cell * 0.2 * digitScale, cell * 0.28)
    for index in 0..<Grid.cellCount {
      if board[index] != 0 {
        let clue = model.isClue(index)
        let text = Text(String(board[index]))
          .font(.system(size: digitSize, weight: clue ? .semibold : .regular, design: .rounded))
          .foregroundStyle(color(for: index, conflicts: conflicts, isClue: clue))
        context.draw(text, at: center(of: index, cell: cell), anchor: .center)
        continue
      }
      let mask = model.candidates[index]
      guard mask != 0 else { continue }
      let origin = rect(for: index, cell: cell).origin
      for value in 1...9 where mask & (1 << value) != 0 {
        let slot = value - 1
        let point = CGPoint(
          x: origin.x + (CGFloat(slot % 3) + 0.5) * cell / 3,
          y: origin.y + (CGFloat(slot / 3) + 0.5) * cell / 3)
        let text = Text(String(value))
          .font(.system(size: noteSize, weight: .regular, design: .rounded))
          .foregroundStyle(.secondary)
        context.draw(text, at: point, anchor: .center)
      }
    }

    if let selected {
      let rect = self.rect(for: selected, cell: cell).insetBy(dx: 1, dy: 1)
      context.stroke(
        Path(roundedRect: rect, cornerRadius: 3),
        with: .color(.accentColor),
        lineWidth: 2)
    }
  }

  private func background(
    index: Int,
    selected: Int?,
    value: UInt8,
    conflicts: Set<Int>,
    wrong: Set<Int>,
    cell: UInt8
  ) -> Color? {
    if conflicts.contains(index) {
      return .red.opacity(0.16)
    }
    if wrong.contains(index) {
      return .orange.opacity(0.18)
    }
    if index == selected {
      return .accentColor.opacity(0.22)
    }
    guard value != 0, cell == value else { return nil }
    return .accentColor.opacity(0.12)
  }

  /// Digits are coloured by where they came from: amber for the puzzle's own
  /// clues, the ordinary foreground (black on a light background, white on a
  /// dark one) for what the person typed, blue for what the solver supplied,
  /// and red the moment a digit clashes with another in its unit.
  private func color(for index: Int, conflicts: Set<Int>, isClue: Bool) -> Color {
    if conflicts.contains(index) { return .red }
    if isClue { return Self.amber(for: colorScheme) }
    return model.showsSolution ? .blue : .primary
  }

  /// Amber, darkened on a light background so it keeps its contrast against
  /// white text; the dark background takes the full-brightness hue.
  private static func amber(for scheme: ColorScheme) -> Color {
    scheme == .dark
      ? Color(red: 1.0, green: 0.78, blue: 0.28)
      : Color(red: 0.62, green: 0.38, blue: 0.0)
  }

  private func rect(for index: Int, cell: CGFloat) -> CGRect {
    CGRect(
      x: CGFloat(index % 9) * cell,
      y: CGFloat(index / 9) * cell,
      width: cell,
      height: cell)
  }

  private func center(of index: Int, cell: CGFloat) -> CGPoint {
    CGPoint(x: (CGFloat(index % 9) + 0.5) * cell, y: (CGFloat(index / 9) + 0.5) * cell)
  }

  // MARK: Input

  private func select(at location: CGPoint, side: CGFloat) {
    let cell = side / 9
    let column = min(8, max(0, Int(location.x / cell)))
    let row = min(8, max(0, Int(location.y / cell)))
    model.select(row * 9 + column)
    isFocused = true
  }

  /// Maps a key press to 1...9, including the symbols a US layout produces for
  /// Shift+digit, so that combination can toggle a pencil mark.
  private static func digit(for press: KeyPress) -> UInt8? {
    if let value = press.characters.first?.wholeNumberValue, (1...9).contains(value) {
      return UInt8(value)
    }
    switch press.characters.first {
    case "!": return 1
    case "@": return 2
    case "#": return 3
    case "$": return 4
    case "%": return 5
    case "^": return 6
    case "&": return 7
    case "*": return 8
    case "(": return 9
    default: return nil
    }
  }

  private func handle(_ press: KeyPress) -> KeyPress.Result {
    if let digit = Self.digit(for: press) {
      if press.modifiers.contains(.shift) {
        model.toggleNote(digit)
      } else {
        model.enter(digit)
      }
      return .handled
    }
    switch press.key {
    case .delete, .deleteForward, .space:
      model.clearSelected()
      return .handled
    case .upArrow:
      model.moveSelection(row: -1, column: 0)
      return .handled
    case .downArrow:
      model.moveSelection(row: 1, column: 0)
      return .handled
    case .leftArrow:
      model.moveSelection(row: 0, column: -1)
      return .handled
    case .rightArrow:
      model.moveSelection(row: 0, column: 1)
      return .handled
    case .escape:
      model.selected = nil
      return .handled
    default:
      return .ignored
    }
  }
}
