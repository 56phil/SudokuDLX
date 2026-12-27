#ifndef SUDOKU_DLX_C_H
#define SUDOKU_DLX_C_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Status codes returned by the functions below.
enum {
  DLX_OK = 0,
  // The puzzle is not 81 characters of digits ('0' for a blank).
  DLX_ERR_MALFORMED = 1,
  // A value appears twice in a row, column or box, so nothing can be solved.
  DLX_ERR_CONTRADICTORY = 2,
};

// Solves one puzzle. `puzzle81` holds 81 digits, or '.' for a blank. Up to
// `maxSolutions` solved grids are written into `out`, which must have room for
// `maxSolutions * 81` bytes; each grid is 81 digits in row-major order.
// `*outCount` receives the number of grids written and `*timedOut` is set when
// the search hit `timeLimitMs` (a non-positive limit means no limit) and the
// results may therefore be incomplete. `*iterations`, when not null, receives
// the number of search nodes the engine visited.
int dlx_solve_puzzle(const char *puzzle81, int maxSolutions, int timeLimitMs,
                     unsigned char *out, int *outCount, int *timedOut,
                     unsigned long long *iterations);

// Returns 1 when a value is repeated in a row, column or box.
int dlx_clues_conflict(const char *puzzle81);

#ifdef __cplusplus
}
#endif

#endif
