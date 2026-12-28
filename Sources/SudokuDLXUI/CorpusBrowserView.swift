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

/// Which puzzles the list shows, read from the stored history.
private enum CorpusFilter: String, CaseIterable, Identifiable {
  case all
  case unsolved
  case started
  case solved

  var id: String { rawValue }

  var title: String {
    switch self {
    case .all: "All puzzles"
    case .unsolved: "Unsolved"
    case .started: "In progress"
    case .solved: "Solved"
    }
  }
}

/// A searchable list of the puzzles in a corpus. Picking one hands it back to
/// the caller, which loads it into the grid.
public struct CorpusBrowserView: View {
  public let corpus: Corpus
  public let history: CorpusHistory?
  public let onSelect: (SudokuDLXKit.Grid) -> Void

  @State private var query = ""
  @State private var sort: CorpusSort = .corpus
  @State private var filter: CorpusFilter = .all
  @State private var reverseOrder = false
  /// Node counts worked out on demand for the rows that come into view; the
  /// engine solves a puzzle in well under a millisecond, so a row costs less
  /// than the thumbnail beside it.
  @State private var iterations: [Int: Int] = [:]
  /// Progress of the whole-corpus rating that difficulty order needs, so a
  /// multi-thousand-puzzle scan is not a silent freeze.
  @State private var ratingProgress: (done: Int, total: Int)?
  @Environment(\.dismiss) private var dismiss

  public init(
    corpus: Corpus,
    history: CorpusHistory? = nil,
    onSelect: @escaping (SudokuDLXKit.Grid) -> Void
  ) {
    self.corpus = corpus
    self.history = history
    self.onSelect = onSelect
  }

  public var body: some View {
    let matched = matches
    NavigationStack {
      VStack(spacing: 0) {
        #if os(macOS)
          controls
          Divider()
        #endif
        List {
          Section {
            ForEach(matched, id: \.self) { index in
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
                  trailing(for: index)
                }
                // Without this the plain button only reacts inside its labels, so
                // most of the row is dead to a click — and to a UI test's tap.
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityIdentifier("corpus-row-\(index)")
              .accessibilityLabel(accessibilityLabel(for: index))
              .task { await loadDifficulty(index) }
            }
          } header: {
            HStack(spacing: 8) {
              Text(headerText(for: matched))
              Spacer()
              if let rating = ratingProgress {
                ProgressView()
                  .controlSize(.small)
                Text("rating \(rating.done) of \(rating.total)")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
            }
          }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Puzzle digits, e.g. 530070")
        .navigationTitle(corpus.name)
      }
      .onDisappear { history?.flush() }
      .toolbar {
        #if os(iOS)
          // iOS gets its search bar from .searchable, so the sort control rides
          // in the toolbar instead of a header row.
          ToolbarItem(placement: .primaryAction) {
            Menu {
              Picker("Sort by", selection: $sort) {
                ForEach(CorpusSort.allCases) { order in
                  Text(order.title).tag(order)
                }
              }
              .pickerStyle(.inline)
              Divider()
              Toggle(isOn: $reverseOrder) {
                Label("Reverse order", systemImage: "arrow.up.arrow.down")
              }
            } label: {
              Label("Sort", systemImage: "arrow.up.arrow.down")
            }
          }
          ToolbarItem(placement: .primaryAction) {
            Menu {
              Picker("Show", selection: $filter) {
                ForEach(CorpusFilter.allCases) { option in
                  Text(option.title).tag(option)
                }
              }
              .pickerStyle(.inline)
            } label: {
              Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
            }
          }
        #endif
        ToolbarItem(placement: .confirmationAction) {
          Button("Close") { dismiss() }
        }
      }
      // Sorting by difficulty needs every node count, not just the visible
      // rows', so the whole corpus is rated once when that order is chosen.
      .task(id: sort) {
        if sort == .difficulty { await rateEverything() }
      }
    }
    #if os(macOS)
      // Wide enough for the search field, the filter, the sort pop-up and the
      // reverse toggle on one line: at 360 the toggle was pushed past the
      // sheet's edge. Only the Mac needs a floor: on iOS the sheet is the
      // screen, and a 660-point minimum pushed the title and rows off the left
      // edge of the phone.
      .frame(minWidth: 660, minHeight: 460)
    #endif
  }

  /// A search field, a filter and a sort control, always visible: `.searchable`
  /// has no home in a macOS sheet, and a toolbar item there collapses out of
  /// sight.
  private var controls: some View {
    HStack(spacing: 10) {
      TextField("Puzzle digits, e.g. 530070", text: $query)
        .textFieldStyle(.roundedBorder)
        .frame(minWidth: 140, maxWidth: 220)
      Spacer()

      Picker("Show", selection: $filter) {
        ForEach(CorpusFilter.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      .labelsHidden()
      .pickerStyle(.menu)
      .frame(width: 140)
      .fixedSize()
      .accessibilityIdentifier("corpus-filter")

      Picker("Sort by", selection: $sort) {
        ForEach(CorpusSort.allCases) { order in
          Text(order.title).tag(order)
        }
      }
      .labelsHidden()
      .pickerStyle(.menu)
      .frame(width: 160)
      .fixedSize()
      .accessibilityIdentifier("corpus-sort")

      Toggle(isOn: $reverseOrder) {
        Label("Reverse", systemImage: "arrow.up.arrow.down")
      }
      .toggleStyle(.button)
      .fixedSize()
      .accessibilityIdentifier("corpus-reverse")
      .help("Reverse the order")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
  }

  /// Every matching puzzle, in the chosen order. `List` virtualises, so the
  /// whole corpus stays reachable by scrolling; the old 2,000-row cap silently
  /// hid everything past it — which, in difficulty order, was every hard puzzle.
  private var matches: [Int] {
    let ordered = corpus.indices(
      matching: query, sortedBy: sort, history: history, iterations: iterations,
      reversed: reverseOrder)
    guard filter != .all else { return ordered }
    return ordered.filter { index in
      let record = history?.record(for: corpus.puzzleKey(at: index))
      switch filter {
      case .all: return true
      case .unsolved: return record?.lastSolved == nil
      case .started: return record?.lastSolved == nil && record?.lastLoaded != nil
      case .solved: return record?.lastSolved != nil
      }
    }
  }

  private func headerText(for matched: [Int]) -> String {
    let base =
      query.isEmpty && filter == .all
      ? "\(corpus.count) puzzles"
      : "\(matched.count) of \(corpus.count) matching"
    guard corpus.skippedLines > 0 else { return base }
    return "\(base) · \(corpus.skippedLines) lines skipped"
  }

  // MARK: Difficulty and history

  private func difficulty(for index: Int) -> Difficulty? {
    if let known = iterations[index] { return Difficulty(iterations: known) }
    if let cached = history?.record(for: corpus.puzzleKey(at: index))?.iterations {
      return Difficulty(iterations: cached)
    }
    return nil
  }

  @ViewBuilder
  private func trailing(for index: Int) -> some View {
    let record = history?.record(for: corpus.puzzleKey(at: index))
    VStack(alignment: .trailing, spacing: 2) {
      Text(difficulty(for: index)?.title ?? "…")
        .font(.caption.weight(.semibold))
        .foregroundStyle(color(for: difficulty(for: index)))
      if let best = record?.solveSeconds {
        Text("best \(seconds(best))")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      if let solved = record?.lastSolved {
        Text("solved \(Self.day.string(from: solved))")
          .font(.caption2)
          .foregroundStyle(.tertiary)
      } else if let loaded = record?.lastLoaded {
        Text("opened \(Self.day.string(from: loaded))")
          .font(.caption2)
          .foregroundStyle(.tertiary)
      }
    }
  }

  private func color(for difficulty: Difficulty?) -> Color {
    switch difficulty {
    case .veryEasy: .teal
    case .easy: .green
    case .medium: .yellow
    case .difficult: .orange
    case .veryDifficult: .red
    case nil: .secondary
    }
  }

  /// Rates every puzzle that has no node count yet, off the main actor, in
  /// batches so the header can report progress, and folds the results into one
  /// ratings write.
  private func rateEverything() async {
    let missing = corpus.puzzles.indices.filter { difficulty(for: $0) == nil }
    guard !missing.isEmpty else { return }
    ratingProgress = (0, missing.count)
    defer { ratingProgress = nil }

    var pairs: [PuzzleKey: Int] = [:]
    var start = 0
    while start < missing.count {
      guard !Task.isCancelled else { return }
      let end = min(start + 512, missing.count)
      let slice = Array(missing[start..<end])
      let values = await Task.detached(priority: .utility) { [corpus] in
        slice.map { Solver.solve(corpus.puzzles[$0], maxSolutions: 1).firstSolutionNodes }
      }.value
      for (offset, index) in slice.enumerated() {
        iterations[index] = values[offset]
        pairs[corpus.puzzleKey(at: index)] = values[offset]
      }
      start = end
      ratingProgress = (start, missing.count)
    }
    history?.cacheIterations(pairs)
    history?.flush()
  }

  private func accessibilityLabel(for index: Int) -> String {
    let record = history?.record(for: corpus.puzzleKey(at: index))
    var parts = ["Puzzle \(index + 1)", difficulty(for: index)?.title ?? "difficulty unknown"]
    if let solved = record?.lastSolved {
      parts.append("last solved \(solved.formatted(date: .abbreviated, time: .shortened))")
    }
    if let seconds = record?.solveSeconds {
      parts.append("best time \(self.seconds(seconds))")
    }
    return parts.joined(separator: ", ")
  }

  private static let day: DateFormatter = {
    let formatter = DateFormatter()
    formatter.setLocalizedDateFormatFromTemplate("dMMM")
    return formatter
  }()

  private func seconds(_ value: TimeInterval) -> String {
    value < 1
      ? String(format: "%.0f ms", value * 1000)
      : String(format: "%.1f s", value)
  }

  /// Solves the puzzle once, off the main actor, to learn its node count; the
  /// answer is cached in the history so the browser pays for it only once.
  private func loadDifficulty(_ index: Int) async {
    guard difficulty(for: index) == nil else { return }
    let puzzle = corpus.puzzles[index]
    let iterations = await Task.detached(priority: .utility) {
      Solver.solve(puzzle, maxSolutions: 1).firstSolutionNodes
    }.value
    self.iterations[index] = iterations
    history?.cacheIterations(iterations, for: corpus.puzzleKey(at: index))
  }
}
