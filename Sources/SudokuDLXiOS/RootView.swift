import SudokuDLXKit
import SudokuDLXUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iPhone and iPad layout: the board on top, a number pad under it, and the
/// solve and navigation controls at the bottom. The keyboard entry the macOS
/// build relies on needs a hardware keyboard, so the pad is the primary input.
struct RootView: View {
  @Bindable var model: BoardModel
  @State private var isImporting = false
  @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .system
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    GeometryReader { proxy in
      let boardSide = max(240, proxy.size.width - 32)
      ScrollView {
        VStack(spacing: 12) {
          BoardView(model: model)
            .frame(width: boardSide, height: boardSide)
          statusRow
          if model.isCompleteByHand {
            CompletionBanner { model.loadRandomPuzzle() }
          }
          if !model.solutions.isEmpty {
            solutionNavigation
          }
          // While an answer is on screen there is nothing to type, so the pad,
          // the checks and Solve give way to the solution controls.
          if !model.showsSolution {
            NumberPad(
              enter: { model.enter($0) },
              erase: { model.clearSelected() },
              toggleNotes: { model.notesMode.toggle() },
              notesMode: model.notesMode,
              disabled: model.selected == nil)
            actionsRow
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .preferredAppearance(appearance)
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        model.resumeHandTimer()
      } else {
        model.pauseHandTimer()
      }
    }
    .onChange(of: model.announcement) { _, announcement in
      guard UIAccessibility.isVoiceOverRunning, let announcement else { return }
      UIAccessibility.post(notification: .announcement, argument: announcement.text)
    }
    .sensoryFeedback(.success, trigger: model.isCompleteByHand) { _, completed in completed }
    .sensoryFeedback(.warning, trigger: model.conflicts.count) { old, new in new > old }
    .navigationTitle(model.sampleName ?? "Sudoku DLX")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Menu {
          Section("Puzzle") {
            Button("New puzzle") { model.loadRandomPuzzle() }
          }
          Menu("Samples") {
            ForEach(model.samples) { sample in
              Button(sample.name) { model.load(sample) }
            }
          }
          Section("Puzzle files") {
            Button("Browse bundled corpus") { model.openBundledCorpus() }
            Button("Open a puzzles file…") { isImporting = true }
          }
          Section("Appearance") {
            Picker("Appearance", selection: $appearance) {
              ForEach(AppearanceMode.allCases) { mode in
                Label(mode.title, systemImage: mode.symbolName).tag(mode)
              }
            }
            .pickerStyle(.inline)
          }
          Section("Options") {
            Toggle(isOn: $model.editingGivens) {
              Label("Edit givens", systemImage: "lock.open")
            }
            Toggle(isOn: $model.showsTimer) {
              Label("Show timer", systemImage: "timer")
            }
          }
        } label: {
          Label("Menu", systemImage: "square.grid.3x3")
        }
      }
      ToolbarItemGroup(placement: .topBarTrailing) {
        Button {
          model.undo()
        } label: {
          Label("Undo", systemImage: "arrow.uturn.backward")
        }
        .disabled(!model.canUndo)
        Button {
          model.redo()
        } label: {
          Label("Redo", systemImage: "arrow.uturn.forward")
        }
        .disabled(!model.canRedo)
        Button {
          model.pastePuzzle()
        } label: {
          Label("Paste", systemImage: "doc.on.clipboard")
        }
        Button {
          model.clearAll()
        } label: {
          Label("Clear", systemImage: "trash")
        }
      }
    }
    .fileImporter(
      isPresented: $isImporting,
      allowedContentTypes: [.plainText, .text],
      allowsMultipleSelection: false
    ) { result in
      if case .success(let urls) = result, let url = urls.first {
        model.importCorpus(from: url)
      }
    }
    .sheet(item: $model.browserCorpus) { corpus in
      CorpusBrowserView(corpus: corpus, history: model.history) { grid in
        model.load(grid)
      }
    }
    .alert(
      "Could not open puzzles",
      isPresented: Binding(
        get: { model.importFailure != nil },
        set: { if !$0 { model.importFailure = nil } }
      )
    ) {
      Button("OK", role: .cancel) { model.importFailure = nil }
    } message: {
      Text(model.importFailure ?? "")
    }
  }

  private var statusRow: some View {
    HStack(spacing: 8) {
      Circle()
        .fill(indicatorColor)
        .frame(width: 8, height: 8)
      Text(model.statusText)
        .font(.subheadline)
      if model.editingGivens {
        Text("Givens unlocked")
          .font(.caption)
          .foregroundStyle(.orange)
      }
      Spacer()
      if model.isSolving || model.isChecking {
        ProgressView()
          .controlSize(.small)
      }
      if let detail = model.solveDetailText {
        Text(detail)
          .font(.subheadline.monospacedDigit())
          .foregroundStyle(.secondary)
      } else if model.showsTimer && model.isTiming {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text(model.handSolveLabel(at: context.date))
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  private var indicatorColor: Color {
    switch model.status {
    case .ready: return .secondary
    case .solved: return model.solutions.count == 1 ? .green : .orange
    case .noSolution, .contradictoryClues, .failed: return .red
    case .timedOut: return .yellow
    }
  }

  /// Check, Hint and Solve share one row so the primary action cannot fall off
  /// the bottom of the screen; the three labels split the width evenly and
  /// shrink before truncating.
  private var actionsRow: some View {
    HStack(spacing: 8) {
      Button {
        model.checkDigits()
      } label: {
        Label("Check \(BoardModel.helpPenaltyText)", systemImage: "checkmark.circle")
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .frame(maxWidth: .infinity)
      }
      .disabled(!model.canCheck)

      Button {
        model.hint()
      } label: {
        Label("Hint \(BoardModel.helpPenaltyText)", systemImage: "lightbulb")
          .lineLimit(1)
          .minimumScaleFactor(0.8)
          .frame(maxWidth: .infinity)
      }
      .disabled(!model.canHint)

      Button {
        model.solve()
      } label: {
        Group {
          if model.isSolving {
            ProgressView()
          } else {
            Label("Solve", systemImage: "play.fill")
              .lineLimit(1)
              .minimumScaleFactor(0.8)
          }
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .disabled(model.isSolving)
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
    .frame(maxWidth: .infinity)
  }

  private var solutionNavigation: some View {
    HStack(spacing: 12) {
      Button {
        model.stepSolution(-1)
      } label: {
        Image(systemName: "chevron.left")
      }
      .disabled(!model.canStepSolutions)

      Text(solutionLabel)
        .font(.subheadline.monospacedDigit())
        .frame(maxWidth: .infinity)

      Button {
        model.stepSolution(1)
      } label: {
        Image(systemName: "chevron.right")
      }
      .disabled(!model.canStepSolutions)

      Button(model.showsSolution ? "Puzzle" : "Solution") {
        model.toggleSolutionView()
      }
    }
    .buttonStyle(.bordered)
  }

  private var solutionLabel: String {
    guard !model.solutions.isEmpty else { return "No solutions" }
    let index = model.solutionIndex + 1
    return "\(index) of \(model.solutions.count)\(model.hasMoreSolutions ? "+" : "")"
  }
}

/// Digit entry for touch: 1–9 in a three-by-three grid, with the notes mode
/// toggle and erase beside it so a pencil mark is one tap away, not a trip to
/// another row.
private struct NumberPad: View {
  let enter: (UInt8) -> Void
  let erase: () -> Void
  let toggleNotes: () -> Void
  let notesMode: Bool
  let disabled: Bool

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

  var body: some View {
    VStack(spacing: 8) {
      LazyVGrid(columns: columns, spacing: 8) {
        ForEach(1...9, id: \.self) { value in
          Button {
            enter(UInt8(value))
          } label: {
            Text(String(value))
              .font(.title2)
              .frame(maxWidth: .infinity, minHeight: 44)
          }
          .buttonStyle(.bordered)
          .disabled(disabled)
        }
      }
      HStack(spacing: 8) {
        Button {
          toggleNotes()
        } label: {
          Label(
            notesMode ? "Notes on" : "Notes",
            systemImage: notesMode ? "pencil.circle.fill" : "pencil"
          )
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(notesMode ? Color.accentColor : nil)

        Button {
          erase()
        } label: {
          Label("Erase", systemImage: "delete.left")
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(disabled)
      }
    }
  }
}

#Preview {
  NavigationStack {
    RootView(model: BoardModel())
  }
}
