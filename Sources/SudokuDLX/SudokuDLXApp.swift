import SudokuDLXUI
import SwiftUI

@main
struct SudokuDLXApp: App {
  @State private var model = BoardModel()
  @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .system

  var body: some Scene {
    WindowGroup("Sudoku DLX") {
      ContentView(model: model)
        .preferredAppearance(appearance)
        .frame(minWidth: 880, minHeight: 640)
    }
    .windowResizability(.contentMinSize)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Puzzle") { model.loadRandomPuzzle() }
          .keyboardShortcut("n")
        Button("Clear Grid") { model.clearAll() }
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Undo") { model.undo() }
          .keyboardShortcut("z", modifiers: .command)
          .disabled(!model.canUndo)
        Button("Redo") { model.redo() }
          .keyboardShortcut("z", modifiers: [.command, .shift])
          .disabled(!model.canRedo)
      }
      CommandGroup(after: .sidebar) {
        Button("Browse Corpus…") { model.openBundledCorpus() }
          .keyboardShortcut("b", modifiers: .command)
        Divider()
        Picker("Appearance", selection: $appearance) {
          ForEach(AppearanceMode.allCases) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.inline)
      }
      CommandMenu("Solver") {
        Button("Solve") { model.solve() }
          .keyboardShortcut(.return, modifiers: .command)
        Button("Check Digits") { model.checkDigits() }
        Button("Hint") { model.hint() }
        Divider()
        Button(model.showsSolution ? "Show Puzzle" : "Show Solution") {
          model.toggleSolutionView()
        }
        .disabled(model.solutions.isEmpty)
        Button("Next Solution") { model.stepSolution(1) }
          .keyboardShortcut("]", modifiers: .command)
          .disabled(!model.canStepSolutions)
        Button("Previous Solution") { model.stepSolution(-1) }
          .keyboardShortcut("[", modifiers: .command)
          .disabled(!model.canStepSolutions)
        Divider()
        Toggle(
          "Pencil Marks",
          isOn: Binding(
            get: { model.notesMode }, set: { model.notesMode = $0 }))
        Toggle(
          "Edit Givens",
          isOn: Binding(
            get: { model.editingGivens }, set: { model.editingGivens = $0 }))
        Toggle(
          "Show Timer",
          isOn: Binding(
            get: { model.showsTimer }, set: { model.showsTimer = $0 }))
        Divider()
        Button("Copy Grid") { model.copyPuzzle() }
          .keyboardShortcut("c", modifiers: [.command, .shift])
        Button("Paste Puzzle") { model.pastePuzzle() }
          .keyboardShortcut("v", modifiers: [.command, .shift])
      }
    }
  }
}
