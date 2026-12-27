import SudokuDLXUI
import SwiftUI

@main
struct SudokuDLXApp: App {
  @State private var model = BoardModel()

  var body: some Scene {
    WindowGroup("Sudoku DLX") {
      ContentView(model: model)
        .frame(minWidth: 880, minHeight: 640)
    }
    .windowResizability(.contentMinSize)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Clear Grid") { model.clearAll() }
          .keyboardShortcut("n")
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Undo") { model.undo() }
          .keyboardShortcut("z", modifiers: .command)
          .disabled(!model.canUndo)
      }
      CommandMenu("Solver") {
        Button("Solve") { model.solve() }
          .keyboardShortcut(.return, modifiers: .command)
        Divider()
        Button("Copy Grid") { model.copyPuzzle() }
          .keyboardShortcut("c", modifiers: [.command, .shift])
        Button("Paste Puzzle") { model.pastePuzzle() }
          .keyboardShortcut("v", modifiers: [.command, .shift])
      }
    }
  }
}
