#pragma once

#include <cstddef>
#include <string>
#include <vector>

namespace sudoku {

constexpr int kSize = 9;
constexpr int kBox = 3;
constexpr int kCells = kSize * kSize;

using Grid = int[kSize][kSize]; // NOLINT(modernize-avoid-c-arrays)

// Parses an 81-character string of digits ('0' or '.' for a blank). Returns
// false when the length is wrong or a character is not a digit.
bool parsePuzzle(const std::string &rawPuzzle, Grid grid);

// 81-digit representation of a grid.
std::string gridToDigits(const Grid grid);

// True when no value appears twice in a row, column or box.
bool cluesAreConsistent(const Grid grid);

struct SolveReport {
  // Solved grids as 81-digit strings, in discovery order.
  std::vector<std::string> solutions;
  // True when the search stopped at the time limit, so `solutions` is partial.
  bool timedOut = false;
  // True when the clues contradict one another; nothing was searched.
  bool contradictoryClues = false;
  // Search nodes visited, which is what the difficulty buckets are based on.
  std::size_t iterations = 0;
};

// Solves an 81-digit puzzle. `maxSolutions` bounds the enumeration and
// `timeLimitMs` the search; a non-positive limit means no limit.
SolveReport solve(const std::string &rawPuzzle, std::size_t maxSolutions,
                  int timeLimitMs);

} // namespace sudoku
