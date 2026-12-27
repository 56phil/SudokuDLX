// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "SudokuDLX",
  platforms: [.macOS(.v14), .iOS(.v17)],
  products: [
    .executable(name: "SudokuDLX", targets: ["SudokuDLX"]),
    .library(name: "SudokuDLXKit", targets: ["SudokuDLXKit"]),
    .library(name: "SudokuDLXUI", targets: ["SudokuDLXUI"]),
  ],
  targets: [
    // The exact-cover engine and the Sudoku encoder, unchanged from the CLI
    // project this app borrows from, behind a small C interface.
    .target(
      name: "DLXCore",
      path: "Sources/DLXCore",
      publicHeadersPath: "include",
      cxxSettings: [.headerSearchPath(".")]
    ),
    .target(
      name: "SudokuDLXKit",
      dependencies: ["DLXCore"],
      path: "Sources/SudokuDLXKit",
      resources: [.process("Resources")]
    ),
    // The window content both apps share: the board, the model behind it and
    // the sample puzzles they load.
    .target(
      name: "SudokuDLXUI",
      dependencies: ["SudokuDLXKit"],
      path: "Sources/SudokuDLXUI",
      resources: [.process("Resources")]
    ),
    .executableTarget(
      name: "SudokuDLX",
      dependencies: ["SudokuDLXKit", "SudokuDLXUI"],
      path: "Sources/SudokuDLX"
    ),
    .testTarget(
      name: "SudokuDLXKitTests",
      dependencies: ["SudokuDLXKit"],
      path: "Tests/SudokuDLXKitTests"
    ),
    .testTarget(
      name: "SudokuDLXUITests",
      dependencies: ["SudokuDLXKit", "SudokuDLXUI"],
      path: "Tests/SudokuDLXUITests"
    ),
  ],
  cxxLanguageStandard: .cxx17
)
