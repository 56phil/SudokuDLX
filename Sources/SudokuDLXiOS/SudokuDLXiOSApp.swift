import SudokuDLXUI
import SwiftUI

@main
struct SudokuDLXiOSApp: App {
  @State private var model = BoardModel()

  var body: some Scene {
    WindowGroup {
      NavigationStack {
        RootView(model: model)
      }
    }
  }
}
