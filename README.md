# Sudoku DLX

[![ci](https://github.com/56phil/SudokuDLX/actions/workflows/ci.yml/badge.svg?event=pull_request)](https://github.com/56phil/SudokuDLX/actions/workflows/ci.yml)

A native macOS and iOS Sudoku app that solves puzzles with Knuth's Algorithm X
over a dancing-links matrix — the same C++ exact-cover engine as
[Solve_Sudoku_with_DLX](https://github.com/56phil/Solve_Sudoku_with_DLX), behind
SwiftUI.

![Sudoku DLX on macOS in dark mode: amber clues, an entered digit, the hand-solve clock reading 0:32 · +4s, and the Check +2s and Hint +2s buttons](docs/screenshot.png)

![The same kind of board on iPhone: amber clues, the number pad, Check +2s and Hint +2s, and the hand-solve clock](docs/screenshot-ios.png)

## What it does

- A 9×9 grid you type into on a Mac (click a cell, `1`–`9`, arrow keys,
  `Delete` or `Space` to clear; the board scales with the window) and tap into
  on an iPhone or iPad (select a cell, then use the number pad). A new puzzle
  lands on its first empty cell,
  and its clues are locked: typing or erasing over a given does nothing, so
  Check and Hint keep testing the puzzle you were handed. **Edit givens** in
  the toolbar menu lifts that lock for correcting a mistyped or pasted puzzle —
  a corrected clue stays a clue, and erasing one removes it from the puzzle.
- **Solve** enumerates answers with the engine and reports how many exist:
  one, several, none, or "contradictory clues" when a value repeats in a row,
  column or box. The search runs off the main thread, so the board stays
  responsive and the control shows progress. The count is bounded by *Stop
  after* (1, 2, 10 or 1,000), so proving a puzzle is *not* unique costs one
  extra answer rather than the whole enumeration. Your grid stays on screen;
  **Solution** swaps in the answer, **Puzzle** swaps it back.
- Each solve reports its **difficulty bucket and search size** in nodes beside
  the status, and the answers are navigable with the chevrons.
- A hand-solve clock ticks beside the status while the grid is unfinished. It
  pauses when the app leaves the foreground and resumes from the saved time on
  the next launch, so only the time you spent playing counts; on completion it
  stops and the status reads *Solved in m:ss*; **Show timer** in the same menu
  hides the clock and that final time, and the choice is remembered. Once you
  take help, the label also shows what it cost, as in `1:23 · +4s`. Finishing
  the grid yourself raises a **Solved** banner whose *Next puzzle* button draws
  another one.
- **Check** compares your entered digits with the puzzle's answer and tints the
  wrong ones orange; **Hint** fills the selected empty cell with one answer
  digit as an undoable entry. Both cost two seconds on the hand-solve clock,
  which their buttons state as `+2s`: a check that reaches an answer and a hint
  that fills a cell each add two seconds, while a check with nothing entered and
  a refused hint are free.
- **Pencil marks**: the *Notes* key beside *Erase* (or `⇧` plus a digit on a
  Mac) turns 1–9 into candidate marks in the selected empty cell; Clear wipes a
  cell's marks.
- Digits are coloured by origin: **amber** for the puzzle's own clues, **black**
  (white in dark mode) for what you type, **blue** for what the solver filled
  in, and **red** the moment a digit repeats in its row, column or box. The
  status line separates clues from entered digits.
- Undo steps back through every edit, cell by cell, and brings back a grid that
  *Clear* wiped; **Redo** replays what undo removed, until a new edit or a
  *Clear* ends that branch. `⌘Z` and `⇧⌘Z` on a Mac, two toolbar buttons on iOS;
  a puzzle is remembered on that stack when a new one replaces work you had
  typed, so a mis-tap in the corpus list is recoverable.
- Follows the system appearance, or takes **System / Light / Dark** from
  **View ▸ Appearance** on a Mac and from the toolbar menu on iOS; the choice is
  remembered.
- VoiceOver reads the board cell by cell — row, column, digit, and whether it is
  a clue, an entry or a solver digit — double-tapping a cell selects it, and
  status changes (a solve, wrong digits, a finished grid) are announced. Digits
  also follow the system text size; a haptic marks a new conflict and a
  completed grid.
- Opens on a **random puzzle from the corpus**, not a fixed one. The grid, your
  entries and the puzzle's name are saved as you go and restored on the next
  launch; **New puzzle** (`⌘N` on a Mac, the toolbar menu on iOS) draws another.
- Copy a grid out as 81 digits, or paste one in.
- Ten bundled samples, including Platinum Blonde and AI Escargot.
- A **puzzle corpus**: the 7,463-puzzle `r5M.txt` set ships with the app and
  opens in a searchable list — clue-pattern thumbnail, clue count, tap to load.
  The list can be filtered to **unsolved**, **in progress** or **solved**
  puzzles. Any puzzle file can be opened the same way: 81-digit lines,
  `puzzle,solution` lines, or a results file with `#` markers. A file that
  parses only partly still opens, and the browser header says how many
  entry-like lines it skipped; a file with nothing usable raises an alert naming
  it.
- Each corpus row also carries its history: **difficulty 1–5** from the number
  of search nodes the engine visits for the first solution — very easy ≤ 35,
  easy 36–43, medium 44–55, difficult 56–300, very difficult above 300. The
  cut-offs are the shipped corpus's normal-distribution quantiles, measured on
  its 7,463 puzzles, so the levels hold 8 / 24 / 37 / 23 / 7 % and no bucket
  drops below 512 puzzles; they are derived from the stored node count, so
  moving one re-labels existing history without a migration. Also on the row:
  the date it was last **opened** and **solved**, and your **best** time. That
  best is the hand-solve clock only: tapping *Solve* records that the engine
  answered, the date and the node count, but never a millisecond "time" to
  beat. The list sorts by corpus order, difficulty, recently opened, recently
  solved or fastest solved;
  choosing difficulty rates the whole corpus once (about a third of a second)
  and caches the node counts, showing how far the rating has got, so the order
  is complete rather than limited to what you have played. Every matching
  puzzle is listed — the list virtualises, so the hard end of the corpus is
  reachable by scrolling. On a Mac the browser puts its search field, filter
  and sort pop-up above the list; on iOS the sort and filter controls sit in
  the sheet's toolbar and search is the standard search bar.

## Build and run

macOS 14 or newer, iOS 17 or newer, Xcode 16 or newer.

### macOS

```sh
swift build            # compile
./build-app.sh         # assemble and ad-hoc sign dist/SudokuDLX.app
open dist/SudokuDLX.app
```

`swift run` also works for a quick look, but the menu bar and Dock icon behave
properly only in the bundle.

Installing an ad-hoc signed copy on another Mac needs a right-click → *Open* the
first time; see [UNSIGNED_INSTALL.md](UNSIGNED_INSTALL.md).

### iOS

SwiftPM cannot produce an `.app` for a device or a simulator, so the iOS app is
an Xcode target generated from `project.yml`:

```sh
xcodegen generate      # writes SudokuDLX.xcodeproj
open SudokuDLX.xcodeproj
```

Or from the command line:

```sh
xcodebuild -project SudokuDLX.xcodeproj -scheme SudokuDLXiOS \
  -destination "platform=iOS Simulator,id=$(scripts/ios-udid.sh)" \
  -derivedDataPath .build/ios build
```

`scripts/ios-udid.sh` prints the UDID of an available iPhone simulator on the
newest runtime; `-destination 'platform=iOS Simulator,name=iPhone 17'` resolves
to no device here, which is why the script exists.

Signing for a device needs a development team selected in the target's
*Signing & Capabilities* tab; simulator builds run unsigned.

`scripts/archive-ios.sh` turns the same project into a Release archive and an
App Store `.ipa`; it needs `TEAM_ID` and that team's signing assets, and can
upload with App Store Connect API key variables. See the script header.

## Release status

- **macOS** ships as an ad-hoc signed `.app` in a zip, built by
  `scripts/release.sh`. It is not notarized, so a first launch on another Mac
  needs right-click → *Open*; see [UNSIGNED_INSTALL.md](UNSIGNED_INSTALL.md).
  The bundle carries `PrivacyInfo.xcprivacy` (UserDefaults, reason `CA92.1`),
  mirroring the iOS target's manifest.
- **iOS distribution is paused.** The Apple developer account that App Store
  and TestFlight builds depend on is being re-established, so
  `scripts/archive-ios.sh` (and any `--upload`) is not run for now. Simulator
  builds, the UI suite and CI are unaffected.

## How it is put together

| Target | Language | Role |
| --- | --- | --- |
| `DLXCore` | C++17 | Dancing-links solver, the Sudoku→exact-cover encoder, and a small C interface (`include/dlx_c.h`) |
| `SudokuDLXKit` | Swift | `Grid`, `Solver`, `Corpus`, `CorpusLibrary`, `CorpusHistory`, `CorpusSort`, `PuzzleKey`, `Difficulty`: parsing, clue-conflict detection, solve reports, per-puzzle history and ratings, sorting, and the bundled 7,463-puzzle corpus |
| `SudokuDLXUI` | SwiftUI | The board, the model behind it, the sample puzzles and the corpus browser, shared by both apps |
| `SudokuDLX` | SwiftUI | macOS window: side panel, menu commands, keyboard entry |
| `SudokuDLXiOS` | SwiftUI | iOS window: number pad, toolbar, navigation title (Xcode target generated from `project.yml`) |

The split is deliberate: everything below the UI is platform-neutral and builds
for both, so the two apps cannot drift apart in behaviour — only in layout and
input.

The exact-cover matrix — the 729 placement rows, each listing the columns a
candidate value covers — is built once per thread and reused for every solve on
it: a search fixes the clues into it, runs, and releases them again. It is
thread-local because solves run on the concurrency pool, sometimes while the
corpus browser is rating puzzles on another thread. The engine checks a deadline
and a cancellation flag every 1,024 search nodes instead of per node; that is
why a solve has both a solution cap and a 2.5 s time limit, and why an edit can
stop a search that is already running.

## Tests

```sh
swift test                 # engine, model, corpus, history and sorting, 83 tests
xcodebuild -project SudokuDLX.xcodeproj -scheme SudokuDLXiOS \
  -destination "platform=iOS Simulator,id=$(scripts/ios-udid.sh)" test    # 24 UI tests
```

`scripts/check.sh` runs the same unit suite with `--enable-code-coverage` and
reads the profile the toolchain writes: the kit, the C++ engine and every model
file under `Sources/SudokuDLXUI` must keep at least 89% of their lines covered,
with the five thinnest files printed so a slide is visible before it is a
failure. The SwiftUI views report 0% there because only the simulator suite
drives them — that is what `--ui` checks — so they are counted and printed but
not gated. A deliberate drop is raised or waived with `MIN_COVERAGE=<n>`.

The eighty-three unit tests cover the wrapper and the engine through it:
unique-solution puzzles, clue preservation, the solution cap, the time limit,
cancellation, contradictory clues, malformed input, a completed grid being its
own solution, the first-answer node count, conflict marking, the 81-digit round
trip, the matrix staying clean between solves — plus corpus parsing, search, the
bundled count, the bundled corpus having no repeated puzzle and exactly one
answer each, and reading a file from disk. The model tests run against an
injected defaults suite and cover undo across a Clear, Clear ending the redo
branch, a new edit ending it too, session restore keeping typed digits out of
the clue mask and a sample's name through a relaunch, pencil marks through
undo and relaunch, check and hint, the solution text following the search that
produced it rather than a later picker change, draws that skip the current
puzzle and prefer never-opened ones, clues refusing
typed and erased digits, the given editor correcting a clue in place and
removing it on erase, the first empty cell being selected on load, the hand-solve
clock pausing, surviving a relaunch and stopping on completion, each hint and
check costing two seconds while a check with nothing entered and a refused hint
cost nothing, that cost showing in the timer label, remembered across a
relaunch and cleared by a fresh puzzle, the timer choice
surviving a relaunch, solving leaving the grid on screen, an undo that brings back
a replaced puzzle, Hint's need for an empty selected cell, and the solve report
naming difficulty and search size instead of microseconds, an engine solve never
becoming the person's best time (with a legacy store's engine timings moved
aside on load), and a corrected or erased clue updating the puzzle's identity.

The iOS UI tests drive the real app in the simulator: the sample menu loads a
puzzle from the resource bundle, a new puzzle is drawn from the corpus and
named after its index, a tap plus a pad digit writes the right cell and *Solve*
leaves no blanks, *Clear* empties the grid, the corpus browser opens, loads its
first puzzle, search narrows the list and the history filter empties the solved
list, undo steps back through two entries
and restores a cleared grid, the appearance can be forced to dark, every cell is
its own accessibility element and activating one selects it, the hand-solve
clock runs, the givens editor corrects a clue only once unlocked, the timer can
be hidden and shown again, finishing the last cell raises the completion banner
and its *Next puzzle* draws another, a pencil mark shows on its cell, *Check*
reports a wrong digit,
*Hint* fills the selected cell, and a typed digit comes back after a relaunch, a
solved puzzle shows its difficulty and solve date in the corpus row, and a
*Solve* run leaves the corpus order alone when the sort is by solve time.

Each UI test launches with `-reset-session`, a fixed `-puzzle` and
`-appearance system`; the model reads those from `UserDefaults` in its
initialiser, so a run starts from a known grid and colour scheme rather than
whatever the previous test left behind.

## Keyboard

| Key | Action |
| --- | --- |
| `1`–`9` | Enter a digit in the selected cell |
| `⇧1`–`⇧9` | Toggle a pencil mark in the selected empty cell |
| `Delete`, `Space` | Clear the selected cell |
| Arrow keys | Move the selection |
| `Escape` | Deselect |
| `⌘↩` | Solve |
| `⌘]`, `⌘[` | Next, previous solution |
| `⌘Z` | Undo the last edit |
| `⇧⌘Z` | Redo the undo |
| `⌘B` | Open the corpus browser |
| `⌘⇧C`, `⌘⇧V` | Copy the grid, paste a puzzle |
| `⌘N` | Draw a new puzzle from the corpus |

On iPhone and iPad the number pad replaces the keyboard; the toolbar carries the
sample menu, paste and clear. With a hardware keyboard attached, the Mac keys
work there too, since the board is the same view.

## Working locally

`scripts/` holds the same checks CI runs, so a push can be verified before it
leaves the Mac:

| Script | What it does |
| --- | --- |
| `scripts/check.sh [--ui]` | `swift-format` lint, regenerates the Xcode project and fails on drift, then `swift build -c release`, `swift test` with code coverage and a floor on it, plus the iOS UI suite with `--ui` |
| `scripts/install-hooks.sh` | points `core.hooksPath` at `scripts/hooks`, so every push runs `check.sh` |
| `scripts/ios-udid.sh` | prints an available iPhone simulator's UDID on the newest runtime |
| `scripts/release.sh <version> <notes>` | checks, tags, builds the macOS bundle and publishes the release |
| `scripts/archive-ios.sh [--upload]` | archives the iOS app, exports an App Store `.ipa` and, with an API key, uploads it |

`SKIP_CHECKS=1 git push` once, or `CHECK_UI=1 git push` to include the simulator
suite. Hooks are per-clone: run `scripts/install-hooks.sh` after a fresh clone.

## Continuous integration

`.github/workflows/ci.yml` runs one job on a **self-hosted runner on the
maintainer's Mac** (`runs-on: [self-hosted, macOS, sudoku]`), which is just
`scripts/check.sh --ui` with `REQUIRE_XCODEGEN=1` — the same script the pre-push
hook runs. The runner needs `xcodegen` installed, because the script regenerates
the project and fails if the checked-in one differs from `project.yml`; locally,
a missing `xcodegen` only skips that step. Style is enforced by the
`.swift-format` config in the same script, so the formatter cannot drift from
the code either.
The hosted `macos-15` pool queued for the whole acquisition window and then
cancelled the job often enough that the queue, not the build, was the cost.

Fork pull requests wait for approval before they touch that machine, since a
self-hosted runner executes the code it is given. `main` is protected — it takes
a pull request, requires the `macos` check, and merges are squash merges.

The workflow deliberately does not run on pushes, so the badge filters to
`pull_request` runs (`?event=pull_request`); without the filter it would keep
reporting the last push-era run on `main` forever. The job runs for every pull
request, docs included, so the required check always reports instead of leaving
a markdown-only change waiting on a status that never arrives.

## Acknowledgements

- [Karl Hajal's DLX Sudoku solver](https://github.com/KarlHajal/DLX-Sudoku-Solver)
  (2017), the implementation the engine's lineage goes back to.
- The bundled corpus is `r5M.txt` from
  [Solve_Sudoku_with_DLX](https://github.com/56phil/Solve_Sudoku_with_DLX), whose
  puzzles come from the magictour collection and the Sudoku Exchange puzzle
  bank. [ATTRIBUTION.md](Sources/SudokuDLXKit/Resources/ATTRIBUTION.md) travels
  with the file in the resource bundle and records its blob id, licence, the
  verified properties and what the data does not contain.
- Dr Knuth's *Dancing Links* paper, and Jonathan Chu's explanation of turning a
  Sudoku grid into an exact cover problem — links in the [CLI
  project](https://github.com/56phil/Solve_Sudoku_with_DLX#acknowledgements).

## License

CC0 1.0 Universal, as the CLI project. See [LICENSE](LICENSE).
