import SudokuDLXKit
import SwiftUI

/// A 44-point preview of a puzzle: the clues as filled cells, readable as a
/// pattern at list size where digits would not be.
public struct GridThumbnail: View {
  public let grid: SudokuDLXKit.Grid

  public init(grid: SudokuDLXKit.Grid) {
    self.grid = grid
  }

  public var body: some View {
    Canvas { context, size in
      let cell = min(size.width, size.height) / 9
      for index in 0..<Grid.cellCount where grid[index] != 0 {
        let rect = CGRect(
          x: CGFloat(index % 9) * cell, y: CGFloat(index / 9) * cell,
          width: cell, height: cell)
        context.fill(Path(rect), with: .color(.secondary))
      }
      var frame = Path()
      for i in 0...9 {
        let offset = CGFloat(i) * cell
        frame.move(to: CGPoint(x: offset, y: 0))
        frame.addLine(to: CGPoint(x: offset, y: cell * 9))
        frame.move(to: CGPoint(x: 0, y: offset))
        frame.addLine(to: CGPoint(x: cell * 9, y: offset))
      }
      context.stroke(frame, with: .color(.secondary.opacity(0.35)), lineWidth: 0.5)
    }
    .accessibilityHidden(true)
  }
}

/// A searchable list of the puzzles in a corpus. Picking one hands it back to
/// the caller, which loads it into the grid.
public struct CorpusBrowserView: View {
  public let corpus: Corpus
  public let onSelect: (SudokuDLXKit.Grid) -> Void

  @State private var query = ""
  @Environment(\.dismiss) private var dismiss

  public init(corpus: Corpus, onSelect: @escaping (SudokuDLXKit.Grid) -> Void) {
    self.corpus = corpus
    self.onSelect = onSelect
  }

  public var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(rows, id: \.self) { index in
            Button {
              onSelect(corpus.puzzles[index])
              dismiss()
            } label: {
              HStack(spacing: 12) {
                GridThumbnail(grid: corpus.puzzles[index])
                  .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                  Text("Puzzle \(index + 1)")
                  Text("\(corpus.puzzles[index].clueCount) clues")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
              }
            }
            .accessibilityIdentifier("corpus-row-\(index)")
          }
        } header: {
          Text(headerText)
        }
      }
      .searchable(text: $query, prompt: "Digits in the puzzle")
      .navigationTitle(corpus.name)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Close") { dismiss() }
        }
      }
    }
    .frame(minWidth: 360, minHeight: 460)
  }

  /// Capped so an empty search field does not ask the list for thousands of
  /// rows at once; the header reports how many really matched.
  private var rows: [Int] {
    Array(matches.prefix(2000))
  }

  private var matches: [Int] {
    corpus.indices(matching: query)
  }

  private var headerText: String {
    query.isEmpty
      ? "\(corpus.count) puzzles"
      : "\(matches.count) of \(corpus.count) matching"
  }
}
