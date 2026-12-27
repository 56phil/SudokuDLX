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

// A flag another thread can set to stop a running solve at its next deadline
// check (every 1,024 search nodes). Create one with dlx_cancel_create, set it
// with dlx_cancel_set, and release it with dlx_cancel_destroy. Passing NULL to
// dlx_solve_puzzle means "no cancellation".
typedef struct dlx_cancel dlx_cancel;

dlx_cancel *dlx_cancel_create(void);
void dlx_cancel_set(dlx_cancel *cancel);
void dlx_cancel_destroy(dlx_cancel *cancel);

// Solves one puzzle. `puzzle81` holds 81 digits, or '.' for a blank. Up to
// `maxSolutions` solved grids are written into `out`, which must have room for
// `maxSolutions * 81` bytes; each grid is 81 digits in row-major order.
// `*outCount` receives the number of grids written, `*timedOut` is set when the
// search hit `timeLimitMs` (a non-positive limit means no limit), and
// `*cancelled` when `cancel` was set; in either case the results may be
// incomplete. `*iterations`, when not null, receives the number of search nodes
// the engine visited; `*firstSolutionNodes` the count when the first answer was
// recorded (0 if none).
int dlx_solve_puzzle(const char *puzzle81, int maxSolutions, int timeLimitMs,
                     dlx_cancel *cancel, unsigned char *out, int *outCount,
                     int *timedOut, int *cancelled,
                     unsigned long long *iterations,
                     unsigned long long *firstSolutionNodes);

// Returns 1 when a value is repeated in a row, column or box.
int dlx_clues_conflict(const char *puzzle81);

#ifdef __cplusplus
}
#endif

#endif
