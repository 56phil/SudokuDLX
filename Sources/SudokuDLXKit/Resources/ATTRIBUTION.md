# corpus.txt — provenance and licence

`corpus.txt` is a verbatim copy of `r5M.txt` from
[Solve_Sudoku_with_DLX](https://github.com/56phil/Solve_Sudoku_with_DLX). It
ships inside the app's `SudokuDLXKit` resource bundle, so this note travels with
it wherever the bundle is unpacked.

- 7,463 puzzles, one 81-digit line each (zero is a blank), 611,966 bytes.
- Git blob id `6e7505f9eda80a05593bedcbb3b583b49c587194` — the content hash of
  the upstream file. A copy can be checked offline with
  `git hash-object corpus.txt`.
- Licence: CC0 1.0 Universal, as the repository's [LICENSE](../../../LICENSE).
- The upstream collection draws on the magictour collection and the Sudoku
  Exchange puzzle bank. **There is no per-puzzle attribution**: no source,
  author or date is recorded here or upstream, so individual puzzles cannot be
  traced further than those two collections.

## Verified properties

Measured on the shipped file on 2026-12-28 and enforced by
`Tests/SudokuDLXKitTests/CorpusTests.swift`:

- all 7,463 strings are distinct;
- every puzzle has exactly one solution (solved with a cap of two);
- no puzzle has contradictory clues, and none is already complete;
- clue counts run 17–74, mean 34.2, with 69 puzzles at the 17-clue minimum.

## What is not in the data

Difficulty is **not** a property of the file. The five levels are this solver's
node counts bucketed at fixed cut-offs (see `Difficulty.swift`), so they depend
on the engine and on this corpus's distribution, not on how a person solves. The
file also carries no puzzle id, human rating, symmetry or technique metadata.

Uniqueness is a property of *this* file, not of the format: a user-opened corpus
is not checked for it. `Check` solves with a cap of two and refuses to judge a
puzzle it finds a second solution for; `Hint` fills a cell from the first
solution it finds, which can disagree with digits already entered on such a
puzzle.
