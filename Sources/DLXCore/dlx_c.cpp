#include "dlx_c.h"

#include "sudoku_core.hpp"

#include <atomic>
#include <cstring>
#include <new>
#include <string>

struct dlx_cancel {
  std::atomic<bool> cancelled{false};
};

dlx_cancel *dlx_cancel_create(void) { return new (std::nothrow) dlx_cancel(); }

void dlx_cancel_set(dlx_cancel *cancel) {
  if (cancel != nullptr) {
    cancel->cancelled.store(true, std::memory_order_relaxed);
  }
}

void dlx_cancel_destroy(dlx_cancel *cancel) { delete cancel; }

namespace {

// Copies at most `limit` bytes of the NUL-terminated puzzle, so a malformed
// caller cannot make the parser read past the terminator.
bool readPuzzle(const char *puzzle81, std::string &out) {
  if (puzzle81 == nullptr) {
    return false;
  }
  const std::size_t length = std::strlen(puzzle81);
  if (length != static_cast<std::size_t>(sudoku::kCells)) {
    return false;
  }
  out.assign(puzzle81, length);
  return true;
}

} // namespace

int dlx_solve_puzzle(const char *puzzle81, int maxSolutions, int timeLimitMs,
                     dlx_cancel *cancel, unsigned char *out, int *outCount,
                     int *timedOut, int *cancelled,
                     unsigned long long *iterations,
                     unsigned long long *firstSolutionNodes) {
  if (outCount != nullptr) {
    *outCount = 0;
  }
  if (timedOut != nullptr) {
    *timedOut = 0;
  }
  if (cancelled != nullptr) {
    *cancelled = 0;
  }
  if (iterations != nullptr) {
    *iterations = 0;
  }
  if (firstSolutionNodes != nullptr) {
    *firstSolutionNodes = 0;
  }
  std::string puzzle;
  if (!readPuzzle(puzzle81, puzzle) || out == nullptr || maxSolutions < 1) {
    return DLX_ERR_MALFORMED;
  }

  sudoku::Grid grid = {};
  if (!sudoku::parsePuzzle(puzzle, grid)) {
    return DLX_ERR_MALFORMED;
  }
  if (!sudoku::cluesAreConsistent(grid)) {
    return DLX_ERR_CONTRADICTORY;
  }

  const sudoku::SolveReport report = sudoku::solve(
      puzzle, static_cast<std::size_t>(maxSolutions), timeLimitMs,
      cancel != nullptr ? &cancel->cancelled : nullptr);

  int written = 0;
  for (const std::string &solution : report.solutions) {
    if (written >= maxSolutions ||
        solution.size() != static_cast<std::size_t>(sudoku::kCells)) {
      break;
    }
    std::memcpy(out + static_cast<std::size_t>(written) * sudoku::kCells,
                solution.data(), static_cast<std::size_t>(sudoku::kCells));
    ++written;
  }
  if (outCount != nullptr) {
    *outCount = written;
  }
  if (timedOut != nullptr) {
    *timedOut = report.timedOut ? 1 : 0;
  }
  if (cancelled != nullptr) {
    *cancelled = report.cancelled ? 1 : 0;
  }
  if (iterations != nullptr) {
    *iterations = static_cast<unsigned long long>(report.iterations);
  }
  if (firstSolutionNodes != nullptr) {
    *firstSolutionNodes = static_cast<unsigned long long>(report.firstSolutionNodes);
  }
  return DLX_OK;
}

int dlx_clues_conflict(const char *puzzle81) {
  std::string puzzle;
  if (!readPuzzle(puzzle81, puzzle)) {
    return 0;
  }
  sudoku::Grid grid = {};
  if (!sudoku::parsePuzzle(puzzle, grid)) {
    return 0;
  }
  return sudoku::cluesAreConsistent(grid) ? 0 : 1;
}
