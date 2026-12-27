// swift-tools-version: 6.1
import PackageDescription

let package = Package(
  name: "SudokuDLX",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "SudokuDLX", targets: ["SudokuDLX"]),
    .library(name: "SudokuDLXKit", targets: ["SudokuDLXKit"]),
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
      path: "Sources/SudokuDLXKit"
    ),
    .executableTarget(
      name: "SudokuDLX",
      dependencies: ["SudokuDLXKit"],
      path: "Sources/SudokuDLX",
      resources: [.process("Resources")]
    ),
    .testTarget(
      name: "SudokuDLXKitTests",
      dependencies: ["SudokuDLXKit"],
      path: "Tests/SudokuDLXKitTests"
    ),
  ],
  cxxLanguageStandard: .cxx17
)
