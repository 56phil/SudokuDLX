#pragma once

#include <atomic>
#include <chrono>
#include <cstddef>
#include <deque>
#include <vector>

namespace dlx {

// Knuth's Algorithm X ("dancing links") for the exact cover problem.
//
// The matrix is given one row at a time; a row is the set of columns it covers.
// `addRow` returns the row index, and `solve` reports solutions as row indices
// so the caller can map them back to its own domain (a Sudoku value, in the
// solver's case).
class Solver {
public:
  using Clock = std::chrono::steady_clock;

  explicit Solver(int columnCount);
  Solver(const Solver&) = delete;
  Solver& operator=(const Solver&) = delete;
  Solver(Solver&&) = delete;
  Solver& operator=(Solver&&) = delete;
  ~Solver() = default;

  // Adds a row covering the given 0-based column indices, copying the list. The
  // indices must be distinct and in range. Returns the row index.
  int addRow(const std::vector<int>& columns);

  // Same as `addRow` without the copy: the solver keeps a pointer to `columns`.
  // The caller must keep `columns` alive and unchanged for as long as it calls
  // `fixRow` or `solve` on this solver. Never pass a temporary.
  int addRowBorrowed(const std::vector<int>& columns);

  // Forces `row` into every solution by covering its columns before the
  // search starts, as the clues of a Sudoku do. Fixed rows must not overlap;
  // a puzzle is rejected before that can happen.
  void fixRow(int row);

  // Releases every row fixed since construction and clears the search state,
  // restoring the matrix so this solver can be reused for another puzzle.
  void reset();

  // Enumerates exact covers, stopping after `maxSolutions` covers, once the
  // clock passes `deadline`, or when `cancel` (optional) reads true at a
  // deadline check. Each cover lists row indices, fixed rows first and the
  // remaining rows in discovery order.
  std::vector<std::vector<int>>
  solve(std::size_t maxSolutions = static_cast<std::size_t>(-1),
        Clock::time_point deadline = Clock::time_point::max(),
        const std::atomic<bool>* cancel = nullptr);

  // True when the last `solve` call stopped because its deadline passed.
  [[nodiscard]] bool timedOut() const {
    return timedOut_;
  }

  // True when the last `solve` call stopped because `cancel` was set.
  [[nodiscard]] bool cancelled() const {
    return cancelled_;
  }

  // Search nodes visited by the last `solve`: one per recursion entry.
  [[nodiscard]] std::size_t nodes() const {
    return searchNodes_;
  }

  // Search nodes visited when the last `solve` recorded its first cover; 0 when
  // it found none. The corpus difficulty buckets are calibrated on this count,
  // so it does not depend on how many covers the search was allowed to find.
  [[nodiscard]] std::size_t firstSolutionNodes() const {
    return firstSolutionNodes_;
  }

private:
  // The deadline is sampled once every this many search nodes: a clock read
  // costs more than a node visit, so checking it per node dominates the search.
  static constexpr int kClockCheckInterval = 1024;

  struct Node {
    Node* left = nullptr;
    Node* right = nullptr;
    Node* up = nullptr;
    Node* down = nullptr;
    Node* head = nullptr;
    int size = 0;
    int row = -1;
  };

  Node* newNode();
  int addRowColumns(const std::vector<int>& columns);
  void cover(Node* column);
  void uncover(Node* column);
  void search();
  void record();

  std::deque<Node> nodes_;
  Node* root_ = nullptr;
  std::vector<Node*> columns_;
  std::deque<std::vector<int>> ownedRows_;
  std::vector<const std::vector<int>*> rows_;
  std::vector<int> fixedRows_;
  std::vector<int> current_;
  std::vector<std::vector<int>> solutions_;
  std::size_t maxSolutions_ = 0;
  Clock::time_point deadline_ = Clock::time_point::max();
  const std::atomic<bool>* cancel_ = nullptr;
  int nodesUntilClockCheck_ = 0;
  std::size_t searchNodes_ = 0;
  std::size_t firstSolutionNodes_ = 0;
  bool timedOut_ = false;
  bool cancelled_ = false;
};

} // namespace dlx
