# Sudoku DLX

A native macOS Sudoku app that solves puzzles with Knuth's Algorithm X over a
dancing-links matrix — the same C++ exact-cover engine as
[Solve_Sudoku_with_DLX](https://github.com/56phil/Solve_Sudoku_with_DLX), behind
a SwiftUI window.

![Sudoku DLX with the Platinum Blonde puzzle solved](docs/screenshot.png)

## What it does

- A 9×9 grid you type into: click a cell, enter `1`–`9`, move with the arrow
  keys, clear with `Delete` or `Space`.
- **Solve** enumerates answers with the engine and reports how many exist:
  one, several, none, or "contradictory clues" when a value repeats in a row,
  column or box. The count is bounded by *Stop after* (1, 2, 10 or 1,000), so
  proving a puzzle is *not* unique costs one extra answer rather than the whole
  enumeration.
- Solutions are timed per solve and navigable with the chevrons.
- Clues stay bold and neutral; the digits the solver filled in are drawn in the
  accent colour, and a clash between clues is marked red as you type.
- Copy a grid out as 81 digits, or paste one in.
- Ten bundled samples, including Platinum Blonde and AI Escargot.

## Build and run

macOS 14 or newer, Xcode 16 or newer.

```sh
swift build            # compile
./build-app.sh         # assemble and ad-hoc sign dist/SudokuDLX.app
open dist/SudokuDLX.app
```

`swift run` also works for a quick look, but the menu bar and Dock icon behave
properly only in the bundle.

Installing an ad-hoc signed copy on another Mac needs a right-click → *Open* the
first time; see [UNSIGNED_INSTALL.md](UNSIGNED_INSTALL.md).

## How it is put together

| Target | Language | Role |
| --- | --- | --- |
| `DLXCore` | C++17 | Dancing-links solver, the Sudoku→exact-cover encoder, and a small C interface (`include/dlx_c.h`) |
| `SudokuDLXKit` | Swift | `Grid` and `Solver`: parsing, clue-conflict detection, solve reports with timing |
| `SudokuDLX` | SwiftUI | The window, the canvas-drawn board, keyboard input |

The 729-row exact-cover matrix is built once per process and reused for every
solve, so the second solve of a session has no setup cost. The engine checks a
deadline every 1,024 search nodes instead of per node; that is why a solve has
both a solution cap and a 2.5 s time limit.

## Tests

```sh
swift test
```

Nine tests cover the wrapper and the engine through it: unique-solution puzzles,
clue preservation, the solution cap, the time limit, contradictory clues,
malformed input, a completed grid being its own solution, conflict marking, and
the 81-digit round trip.

## Keyboard

| Key | Action |
| --- | --- |
| `1`–`9` | Enter a digit in the selected cell |
| `Delete`, `Space` | Clear the selected cell |
| Arrow keys | Move the selection |
| `Escape` | Deselect |
| `⌘↩` | Solve |
| `⌘⇧C`, `⌘⇧V` | Copy the grid, paste a puzzle |
| `⌘N` | Clear the grid |

## Acknowledgements

- [Karl Hajal's DLX Sudoku solver](https://github.com/KarlHajal/DLX-Sudoku-Solver)
  (2017), the implementation the engine's lineage goes back to.
- Dr Knuth's *Dancing Links* paper, and Jonathan Chu's explanation of turning a
  Sudoku grid into an exact cover problem — links in the [CLI
  project](https://github.com/56phil/Solve_Sudoku_with_DLX#acknowledgements).

## License

CC0 1.0 Universal, as the CLI project. See [LICENSE](LICENSE).
