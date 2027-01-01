import AppKit
import SudokuDLXKit
import SudokuDLXUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
  @Bindable var model: BoardModel
  @State private var isImporting = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    GeometryReader { proxy in
      // The panel plus both paddings and the divider: whatever is left is the
      // board's share of the window, capped by the height it has to fit in.
      let panelWidth: CGFloat = 260
      let side = max(
        360,
        min(
          proxy.size.width - panelWidth - 97,
          proxy.size.height - (model.isCompleteByHand ? 230 : 140)))

      HStack(spacing: 0) {
        VStack(spacing: 16) {
          BoardView(model: model)
            .frame(width: side, height: side)
          statusRow
            .frame(width: side)
          if model.isCompleteByHand {
            CompletionBanner { model.loadRandomPuzzle() }
              .frame(width: side)
          }
          Text("Click a cell, then type 1–9. ⇧digit marks a candidate.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(width: side)
        }
        .padding(24)

        Divider()

        controls
          .frame(width: panelWidth)
          .padding(24)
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
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        model.resumeHandTimer()
      } else {
        model.pauseHandTimer()
      }
    }
    .onChange(of: model.announcement) { _, announcement in
      if let announcement { announce(announcement.text) }
    }
  }

  /// VoiceOver should hear a solve or a wrong-digit count without having to go
  /// looking for the status line.
  private func announce(_ text: String) {
    NSAccessibility.post(
      element: NSApp as Any,
      notification: .announcementRequested,
      userInfo: [
        .announcement: text,
        .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
  }

  private var statusRow: some View {
    HStack(spacing: 10) {
      Circle()
        .fill(indicatorColor)
        .frame(width: 8, height: 8)
      Text(model.statusText)
        .font(.callout)
        .foregroundStyle(.primary)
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
          .font(.callout.monospacedDigit())
          .foregroundStyle(.secondary)
      } else if model.showsTimer && model.isTiming {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text(model.handSolveLabel(at: context.date))
            .font(.callout.monospacedDigit())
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

  private var controls: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(model.sampleName ?? "Untitled grid")
        .font(.headline)

      VStack(alignment: .leading, spacing: 6) {
        Text("Stop after")
          .font(.caption)
          .foregroundStyle(.secondary)
        Picker("Stop after", selection: $model.solutionLimit) {
          Text("One solution").tag(1)
          Text("Two solutions").tag(2)
          Text("Ten solutions").tag(10)
          Text("All solutions (max 1,000)").tag(1000)
        }
        .labelsHidden()
        .pickerStyle(.menu)
      }

      Button {
        model.solve()
      } label: {
        Label("Solve", systemImage: "play.fill")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .keyboardShortcut(.return, modifiers: .command)
      .disabled(model.isSolving)

      HStack(spacing: 8) {
        Button {
          model.checkDigits()
        } label: {
          Label("Check \(BoardModel.helpPenaltyText)", systemImage: "checkmark.circle")
            .frame(maxWidth: .infinity)
        }
        .disabled(!model.canCheck)
        Button {
          model.hint()
        } label: {
          Label("Hint \(BoardModel.helpPenaltyText)", systemImage: "lightbulb")
            .frame(maxWidth: .infinity)
        }
        .disabled(!model.canHint)
      }
      .buttonStyle(.bordered)

      Toggle(isOn: $model.notesMode) {
        Label("Pencil marks (⇧digit)", systemImage: "pencil")
      }

      Toggle(isOn: $model.editingGivens) {
        Label("Edit givens", systemImage: "lock.open")
      }

      Toggle(isOn: $model.showsTimer) {
        Label("Show timer", systemImage: "timer")
      }

      if !model.solutions.isEmpty {
        solutionNavigation
      }

      Divider()

      VStack(alignment: .leading, spacing: 8) {
        Button {
          model.clearAll()
        } label: {
          Label("Clear grid", systemImage: "trash")
            .frame(maxWidth: .infinity)
        }
        Button {
          model.pastePuzzle()
        } label: {
          Label("Paste puzzle", systemImage: "doc.on.clipboard")
            .frame(maxWidth: .infinity)
        }
        Button {
          model.copyPuzzle()
        } label: {
          Label("Copy grid", systemImage: "doc.on.doc")
            .frame(maxWidth: .infinity)
        }
      }
      .buttonStyle(.bordered)

      Divider()

      VStack(alignment: .leading, spacing: 6) {
        Text("Samples")
          .font(.caption)
          .foregroundStyle(.secondary)
        Menu {
          ForEach(model.samples) { sample in
            Button(sample.name) { model.load(sample) }
          }
        } label: {
          Label("Load a sample puzzle", systemImage: "square.grid.3x3")
            .frame(maxWidth: .infinity)
        }
      }

      VStack(alignment: .leading, spacing: 8) {
        Text("Puzzle files")
          .font(.caption)
          .foregroundStyle(.secondary)
        Button {
          model.openBundledCorpus()
        } label: {
          Label("Browse bundled corpus", systemImage: "list.bullet.rectangle")
            .frame(maxWidth: .infinity)
        }
        Button {
          isImporting = true
        } label: {
          Label("Open a puzzles file…", systemImage: "folder")
            .frame(maxWidth: .infinity)
        }
      }
      .buttonStyle(.bordered)

      Spacer()
    }
  }

  private var solutionNavigation: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Button {
          model.stepSolution(-1)
        } label: {
          Image(systemName: "chevron.left")
        }
        .disabled(!model.canStepSolutions)

        Text(solutionLabel)
          .font(.callout.monospacedDigit())
          .frame(maxWidth: .infinity)

        Button {
          model.stepSolution(1)
        } label: {
          Image(systemName: "chevron.right")
        }
        .disabled(!model.canStepSolutions)
      }
      .buttonStyle(.bordered)

      Button {
        model.toggleSolutionView()
      } label: {
        Label(
          model.showsSolution ? "Show puzzle" : "Show solution",
          systemImage: model.showsSolution ? "square.grid.3x3" : "checkmark.square"
        )
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
    }
  }

  private var solutionLabel: String {
    guard !model.solutions.isEmpty else { return "No solutions" }
    let index = model.solutionIndex + 1
    return "\(index) of \(model.solutions.count)\(model.hasMoreSolutions ? "+" : "")"
  }
}

#Preview {
  ContentView(model: BoardModel())
}
