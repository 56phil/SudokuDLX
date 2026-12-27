#include "sudoku_core.hpp"

#include "dlx.hpp"

#include <array>
#include <chrono>
#include <vector>

namespace sudoku {
namespace {

constexpr int kColCount = 4 * kCells;     // 324 constraints
constexpr int kRowCount = kCells * kSize; // 729 candidate placements

void buildSparseMatrix(std::vector<std::array<bool, kColCount>> &matrix) {
  for (auto &row : matrix) {
    row.fill(false);
  }

  // Constraint 1: there can only be one value in any given cell.
  int j = 0;
  int counter = 0;
  for (int i = 0; i < kRowCount; i++) { // iterate over all rows
    matrix[static_cast<std::size_t>(i)][static_cast<std::size_t>(j)] = true;
    counter++;
    if (counter >= kSize) {
      j++;
      counter = 0;
    }
  }

  // Constraint 2: there can only be one instance of a number in any given row.
  int x = 0;
  counter = 1;
  for (j = kCells; j < 2 * kCells; j++) {
    for (int i = x; i < counter * kCells; i += kSize) {
      matrix[static_cast<std::size_t>(i)][static_cast<std::size_t>(j)] = true;
    }
    if ((j + 1) % kSize == 0) {
      x = counter * kCells;
      counter++;
    } else {
      x++;
    }
  }

  // Constraint 3: there can only be one instance of a number in any given
  // column.
  j = 2 * kCells;
  for (int i = 0; i < kRowCount; i++) {
    matrix[static_cast<std::size_t>(i)][static_cast<std::size_t>(j)] = true;
    j++;
    if (j >= 3 * kCells) {
      j = 2 * kCells;
    }
  }

  // Constraint 4: there can only be one instance of a number in any given
  // region.
  x = 0;
  for (j = 3 * kCells; j < kColCount; j++) {
    for (int l = 0; l < kBox; l++) {
      for (int k = 0; k < kBox; k++) {
        const std::size_t rowIndex = static_cast<std::size_t>(x) +
                                     static_cast<std::size_t>(l * kSize) +
                                     static_cast<std::size_t>(k * kCells);
        matrix[rowIndex][static_cast<std::size_t>(j)] = true;
      }
    }

    const int offset = j + 1 - 3 * kCells;
    if (offset % (kBox * kSize) == 0) {
      x += (kBox - 1) * kCells + (kBox - 1) * kSize + 1;
    } else if (offset % kSize == 0) {
      x += kSize * (kBox - 1) + 1;
    } else {
      x++;
    }
  }
}

// The exact-cover matrix never changes, so the column lists of all 729 rows are
// built once and shared by every solve.
const std::vector<std::vector<int>> &placementRows() {
  static const std::vector<std::vector<int>> rows = [] {
    std::vector<std::array<bool, kColCount>> matrix(kRowCount);
    buildSparseMatrix(matrix);

    std::vector<std::vector<int>> result;
    result.reserve(kRowCount);
    for (int i = 0; i < kRowCount; ++i) {
      std::vector<int> columns;
      columns.reserve(4);
      for (int j = 0; j < kColCount; ++j) {
        if (matrix[static_cast<std::size_t>(i)][static_cast<std::size_t>(j)]) {
          columns.push_back(j);
        }
      }
      result.push_back(std::move(columns));
    }
    return result;
  }();
  return rows;
}

// Row `index` of the exact-cover matrix is the placement of value
// `index % 9 + 1` in cell `index / 9`.
int placementCell(int index) { return index / kSize; }
int placementValue(int index) { return index % kSize + 1; }

// A dancing-links matrix with the 729 placement rows already inserted. The
// rows never change, so one of these is built per thread and reused: a solve
// only fixes the clues, searches, and releases them again. Thread-local rather
// than shared because solves run on the concurrency pool, sometimes with the
// corpus browser rating puzzles at the same time.
struct SolverCache {
  dlx::Solver solver{kColCount};

  SolverCache() {
    for (const std::vector<int> &columns : placementRows()) {
      solver.addRowBorrowed(columns);
    }
  }
};

dlx::Solver &solverForThread() {
  thread_local SolverCache cache;
  return cache.solver;
}

} // namespace

bool parsePuzzle(const std::string &rawPuzzle, Grid grid) {
  if (rawPuzzle.size() != static_cast<std::size_t>(kCells)) {
    return false;
  }
  for (int i = 0; i < kCells; ++i) {
    const char digit = rawPuzzle[static_cast<std::size_t>(i)] == '.'
                           ? '0'
                           : rawPuzzle[static_cast<std::size_t>(i)];
    if (digit < '0' || digit > '9') {
      return false;
    }
    grid[i / kSize][i % kSize] = digit - '0';
  }
  return true;
}

std::string gridToDigits(const Grid grid) {
  std::string digits;
  digits.reserve(static_cast<std::size_t>(kCells));
  for (int i = 0; i < kSize; ++i) {
    for (int j = 0; j < kSize; ++j) {
      digits.push_back(static_cast<char>('0' + grid[i][j]));
    }
  }
  return digits;
}

bool cluesAreConsistent(const Grid grid) {
  std::array<unsigned, kSize> rows{};
  std::array<unsigned, kSize> columns{};
  std::array<unsigned, kSize> boxes{};
  for (int i = 0; i < kSize; ++i) {
    for (int j = 0; j < kSize; ++j) {
      const int value = grid[i][j];
      if (value == 0) {
        continue;
      }
      if (value < 0 || value > kSize) {
        return false;
      }
      const int box = (i / kBox) * kBox + j / kBox;
      const unsigned bit = 1U << static_cast<unsigned>(value);
      if ((rows[i] & bit) != 0U || (columns[j] & bit) != 0U ||
          (boxes[box] & bit) != 0U) {
        return false;
      }
      rows[i] |= bit;
      columns[j] |= bit;
      boxes[box] |= bit;
    }
  }
  return true;
}

SolveReport solve(const std::string &rawPuzzle, std::size_t maxSolutions,
                  int timeLimitMs, const std::atomic<bool> *cancel) {
  SolveReport report;
  Grid grid = {};
  if (!parsePuzzle(rawPuzzle, grid)) {
    return report;
  }
  if (!cluesAreConsistent(grid)) {
    report.contradictoryClues = true;
    return report;
  }

  dlx::Solver &solver = solverForThread();
  solver.reset();
  for (int row = 0; row < kSize; ++row) {
    for (int column = 0; column < kSize; ++column) {
      const int value = grid[row][column];
      if (value > 0) {
        solver.fixRow((row * kSize + column) * kSize + (value - 1));
      }
    }
  }

  const auto deadline =
      timeLimitMs <= 0
          ? dlx::Solver::Clock::time_point::max()
          : dlx::Solver::Clock::now() + std::chrono::milliseconds(timeLimitMs);

  const std::vector<std::vector<int>> covers =
      solver.solve(maxSolutions, deadline, cancel);

  report.timedOut = solver.timedOut();
  report.cancelled = solver.cancelled();
  report.iterations = solver.nodes();
  report.firstSolutionNodes = solver.firstSolutionNodes();
  report.solutions.reserve(covers.size());
  for (const std::vector<int> &cover : covers) {
    Grid solved = {};
    for (int index : cover) {
      const int cell = placementCell(index);
      solved[cell / kSize][cell % kSize] = placementValue(index);
    }
    report.solutions.push_back(gridToDigits(solved));
  }
  return report;
}

} // namespace sudoku
