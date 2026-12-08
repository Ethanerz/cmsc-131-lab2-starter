<!--no-pdf-->
# CMSC 131 Lab 2 Starter

[![lab2-checks](https://github.com/WhiteLicorice/cmsc-131-lab2-starter/actions/workflows/test.yml/badge.svg)](https://github.com/WhiteLicorice/cmsc-131-lab2-starter/actions/workflows/test.yml)

A C-callable library of sort, search, and utility routines in assembly. The manual is the assignment. This file is the repository's own notes.

## Layout

```text
Makefile       platform preamble and build rules
bench.c        provided: file I/O, timing, the C-side comparison, the hostile caller
cdecl.h        provided: the calling-convention macros
LICENSE        provided
sort.asm       yours
search.asm     yours
util.asm       yours
run_tests.sh   provided: the correctness gate
tests/         provided: the test corpus
```

## What to Run

On Windows, run these commands in Git Bash, the shell from Block 1. In that
shell, `make` is your alias for `mingw32-make`. On Linux, use your terminal.

```bash
make
make check
```

`make` builds `bench`. `make check` builds, then runs `./run_tests.sh`,
which reports each check and exits nonzero when any of them fail. Each run
is captured first. Its exit status is read before its text is examined,
so a program that prints the right line and then crashes still fails.

## Reading a First Run

The assembly files ship as stubs that assemble and link as-is, so the build
works before you write any code. Right now they do nothing useful, and 19
of the 36 checks fail. The seventeen that pass prove little. Four are files
that arrive empty, single-element, or already sorted. `gcd(0, 0)` expects 0.
The hostile caller cannot be upset by a stub that touches no register. The
rest are argument and file refusals that the harness performs before any
assembly runs. That red run is the correct starting state for a starter. The
badge stays red until you implement the routines.

The provided files are fixtures. The grader compares your fork against the
starter. An edit to `bench.c`, `Makefile`, `run_tests.sh`, or a `tests/`
file appears as a diff in the open.

## Documentation

The three sections at the end of this file are yours. Complete Design Notes
and Subsystem Ownership before the Week 1 progress report. Complete Quirks
and Issues before the Week 3 progress report. Each section says what it
needs. Leave the rest of this file as it is.

---

## Design Notes

Complete this section before the Week 1 progress report and finish it by
Week 3. The syllabus asks for problem analysis, a solution architecture,
and an estimated timeline. The manual's Deliverables section lists what
this activity adds. Keep each part short. Update it when the plan changes.

### Problem analysis

The four routines `bench.c` expects and what each one returns. Which
registers you preserve and why.

`qsort_asm` sorts `n` 32-bit signed integers in place, ascending, with a
recursive Lomuto quicksort. It returns nothing; the result is the
reordered array.

`bsearch_asm` searches a sorted array of 32-bit integers recursively and
returns the matching index or `-1` when the key is absent. It treats `n`
as a count and starts at the inclusive range `lo = 0`, `hi = n - 1`, so an
empty array is handled before indexing the array.

`gcd_asm` computes Euclid's greatest common divisor recursively for
nonnegative operands. It also reports the greatest recursion depth of the
most recent call through the exported `gcd_depth` integer in `.bss`.

`sum_range_asm` returns the sum of the integers from `lo` to `hi`
inclusive, or 0 when `lo > hi`. It calls `bench_callback` once per call
from C and must be reentrant.

#### Registers we preserve and why

The cdecl convention divides registers into two groups. `ebx`, `esi`, `edi`, and `ebp` are callee-saved: a called routine that uses them must restore their incoming values before returning. `eax`, `ecx`, and `edx` are caller-saved, so the caller cannot assume that a call preserves them.

`sum_range_asm` and `sum_range_rec` use only caller-saved registers and do not save `ebx`, `esi`, or `edi`; `enter` and `leave` manage `ebp` for the cdecl frame. The sort routine uses `ebx`, `esi`, and `edi` to retain the array, bounds, and partition state through recursive calls: `qsort_inner` and `partition` push those registers on entry and pop `edi`, `esi`, then `ebx` before returning. This preservation matters for recursion because `qsort_inner` is also a caller: a clobbered `esi` would lose the outer call's array base and could make later swaps use the wrong address.

The final binary search is also explicit about its callee-saved registers. `bsearch_recursive` saves and restores `ebx`, `esi`, and `edi`, which hold `lo`, the array pointer, and `hi` while it recurses; the C-facing `bsearch_asm` itself does not use those registers. The final GCD helper saves and restores `ebx` and `esi`, holding `a` and `b`; `_gcd_asm` calls `gcd_recursive` and only that helper needs the two explicit pushes and pops. Neither search nor GCD uses `edi` in the implementation.

The hostile probe places sentinels in `ebx`, `esi`, and `edi`, calls each routine, and compares the registers afterward. It also compares `esp` to detect a forgotten argument cleanup or an extra pop. A sentinel mismatch means the routine clobbered a callee-saved register, while a nonzero stack offset means cdecl stack balance was violated; changing `ebp` can invalidate the caller's frame and is also a failure. The available `bench.exe --hostile` run reported all four routines preserved the registers and balanced the stack: `Hostile caller: PASS`.

#### Argument passing under cdecl

Under cdecl, the caller pushes function arguments from right to left, and `call` pushes the return address after the arguments. After `enter 0,0`, `[ebp+8]` contains the first argument, `[ebp+12]` contains the second, and additional arguments continue at the next four-byte offsets. Integer or pointer results are returned in `eax`. The caller is responsible for removing pushed arguments after the call, typically with `add esp, 4*n` for `n` arguments.

If the caller forgets `add esp, 4*n`, its arguments remain above the caller's stack pointer. Later pushes, pops, or returns then use the wrong stack locations; the stack drifts and can corrupt the return path or cause a crash. All four internal helpers use the same frame layout: `qsort_inner(arr, lo, hi)` has arguments at `[ebp+8]`, `[ebp+12]`, `[ebp+16]`; `bsearch_recursive(arr, lo, hi, key)` adds `key` at `[ebp+20]`; `gcd_recursive(a, b, level)` has `level` at `[ebp+16]`; and `sum_range_rec(lo, hi)` uses `[ebp+8]` and `[ebp+12]`. Each returns its result in `eax`, and its caller cleans the arguments it pushed.

### Solution architecture

#### Why sum_range_asm is reentrant

Reentrant code can overlap another invocation of itself while keeping each call's arguments and partial results separate. `sum_range_asm` and `sum_range_rec` write neither `.data` nor `.bss`; each invocation keeps its arguments and intermediate values in its own stack frame or registers. The C-facing wrapper calls `_bench_callback` exactly once before recursion. Since C may clobber `eax`, `ecx`, and `edx`, the wrapper reads `lo` and `hi` from its frame after the callback, rather than relying on register copies. Every recursive call gets a distinct frame and argument pair.

Recursion and reentrancy are related only in that both involve nested calls; they are not the same property. A recursive routine can still be non-reentrant if it updates one shared variable. In the non-reentrant example, the outer invocation resets a single `.bss` total and calls the callback. The callback starts the nested invocation, which resets that same total and leaves 5050 there. When the callback returns, the outer invocation resumes at its accumulation loop and adds 1 through 1000 to the nested call's value, returning 505550 instead of 500500. The collision occurs because both invocations use the same storage, not because of recursion itself. The available `bench.exe --reentrancy` run reported 500500 and 5050, a callback count of 2, and `Reentrancy: PASS`.

#### Search and GCD (`search.asm`, `util.asm`)

`bsearch_asm` is the cdecl entry point in `search.asm`. It converts `n`
into the initial inclusive bounds and calls `bsearch_recursive`. That
helper receives `(arr, lo, hi, key)`, uses a fresh stack frame for every
range, and preserves `ebx`, `esi`, and `edi`. It uses signed comparisons
so negative array values compare correctly. The absent-key base case
returns `-1`; a matched element returns its index in `eax`.

The midpoint is computed as `lo + (hi - lo) / 2`, not `(lo + hi) / 2`.
The sum `lo + hi` can exceed 2^31 - 1 once the indices are large, which
wraps it negative and puts the midpoint outside the array. `hi - lo` is
never larger than the array, so it cannot overflow, and adding half of it
back to `lo` stays between `lo` and `hi`. The halving uses `shr eax, 1`.
That is safe because the `lo > hi` base case runs first, so `hi - lo` is
never negative when it is shifted.

`gcd_asm` in `util.asm` resets `gcd_depth` on entry and calls
`gcd_recursive(a, b, level)`. It starts at level 1 and updates
`gcd_depth` only when the current level exceeds the saved peak. `b == 0`
returns `a`; otherwise, it recursively calls `gcd(b, a % b)` at the next
level. The remainder is calculated with `idiv` after `cdq` sign extends
the dividend. Since the public inputs are nonnegative, signed division
produces the Euclidean remainder correctly. For example,
`gcd(1071, 462)` reaches depth 4 and returns 21.

#### Sort (`sort.asm`)

`qsort_asm(arr, n)` is the only sort routine C calls. It returns at once
when n is 0 or 1. Otherwise it calls `qsort_inner(arr, 0, n - 1)` and
removes the three arguments with `add esp, 12`.

`qsort_inner` and `partition` are internal, but they follow the same
rules as cdecl: arguments start at `[ebp+8]`, the result comes back in
`eax`, and `ebx`, `esi` and `edi` are restored before returning. Using
one convention for all three routines means there is only one stack
layout to read.

`qsort_inner` keeps `arr` in `esi`, `lo` in `ebx` and `hi` in `edi`.
`partition` returns the pivot index `p` in `eax`, which the next call
is free to overwrite, so `p` is pushed before the first recursive call
and popped after it.

Frame of one `qsort_inner` call while its first recursive call runs:

```
[ebp+16]  hi
[ebp+12]  lo
[ebp+8]   arr
[ebp+4]   return address
[ebp]     saved ebp          (enter 0,0)
[ebp-4]   caller's ebx
[ebp-8]   caller's esi
[ebp-12]  caller's edi
[ebp-16]  p                  <- esp
          the next call's arr, lo, hi are pushed below this
```

The manual requires the sort to be recursive, and the algorithm needs
it: every call has its own `lo`, `hi` and `p`. Each call gets a fresh
frame, so the outer call's values are still in place when the inner
call returns.

The library is split into `sort.asm`, `search.asm` and `util.asm`.
NASM assembles each into its own object file, and the Makefile links
the three with `bench.c`. That meets the multi-module requirement, and
each owner works in a separate file.

### Measurements

Marc ran five `./bench.exe --sort` invocations per input in Git Bash on a Lenovo running Windows 11 (build 26300), MSYS2 x86_64. Each benchmark invocation reports a mean over 200 sorts; the table shows the median of the five reported times and the median of the five reported ratios. All 25 runs reported `Match: YES`. The sort source was revision `0aafe24` (`feat: recurse on both sides of the pivot`), and the measured checkout was `443fbb9`. The build used GCC 16.2.0 (MSYS2 Rev3) and NASM 3.02. The separate `make check` run completed with all 38 checks passing.

| Input | n | qsort_asm (ms) | C qsort (ms) | Ratio (asm/C), median of 5 |
|---|---|---|---|---|
| random1000.txt | 1000 | 0.051 | 0.084 | 0.61x |
| sorted1000.txt | 1000 | 0.359 | 0.025 | 14.11x |
| reverse1000.txt | 1000 | 0.354 | 0.029 | 13.32x |
| duplicates.txt | 500 | 0.046 | 0.007 | 5.14x |
| identical.txt | 100 | 0.008 | 0.001 | 10.20x |

#### Worst case

The highest measured median ratio is for `sorted1000.txt` at 14.11x. Reverse is close at 13.32x. Their median assembly times are also close: 0.359 ms for sorted and 0.354 ms for reverse. The lower reverse ratio is mainly explained by the different C qsort median (0.029 ms versus 0.025 ms), since the ratio divides assembly time by C qsort time. The 100-element identical input has a 10.20x median ratio, but its C timing is near the timer's display resolution.

With Lomuto partitioning and the last element as pivot, sorted data uses the maximum as pivot and leaves an `n-1:0` split; reverse data uses the minimum and also leaves `n-1:0`; identical data sends all equal keys to one side and degenerates similarly. For 1000-element sorted and reverse inputs, this means about `1000 * 999 / 2 = 499,500` comparisons and roughly 1000 recursive frames, instead of about `n log2(n)`, roughly 10,000 comparisons, for balanced partitions. Sorted is the highest-ratio file in these measurements, while reverse has nearly the same assembly time and similarly quadratic work. The medians printed for time are rounded to 0.001 ms; ratios are calculated from unrounded benchmark timings, so a ratio need not equal the division of the displayed median times.

The random-input ratio (0.61x) is not proof that the assembly sort is inherently faster: C's `qsort` calls `cmp_int` through a function pointer for each comparison, so comparator-call overhead contributes to the C timing. The ratio also depends on the platform's C library.

The timings are printed to 0.001 ms. In `identical.txt`, the C qsort median displays as 0.001 ms and one run displayed as 0.000 ms; its ratio is therefore especially sensitive to timing resolution and the smaller input size.

#### One improvement

A median-of-three pivot would choose from the first, middle, and last values. On sorted and reverse inputs, this should avoid the repeated extreme pivot and move partition work toward balanced `n log2(n)` behavior. For `n=1000`, the rough comparison estimate falls from about 499,500 toward about 10,000, close to 50 times fewer comparisons before counting pivot-selection overhead. That could bring their assembly time and ratio closer to the random case, but no exact ratio can be predicted because the C qsort time is also part of the denominator. Median-of-three does not solve the all-equal case: all candidates are equal, so two-way Lomuto can still make a highly unbalanced split. Three-way partitioning would be a better remedy for many equal keys. Neither improvement was implemented for these measurements.

### Timeline

The commit history records the sort merge on November 19, Marc's sum-range implementation and frame comments on November 29, Ethan's binary-search and GCD implementations on December 6, and the final branch merges on December 8. The measurements and README updates below were completed on December 8. The defense date is not recorded here; the group must confirm it with the instructor.

| Week | Goal | Owner |
|---|---|---|
| 1, Nov 19 | Sort implementation merged | Lunele Iven Moscoso |
| 2, Nov 28-29 | Sum-range scaffold, recursive implementation, and frame comments | Marc Raven Sian |
| 3, Dec 6-8 | Binary search and GCD implemented; teammate branches merged | Ethan Gapulan / all members |
| 4, Dec 8-9 | Measurements and README completed; defense and final submission due by Dec 9 (defense booking must be confirmed) | Marc Raven Sian / all members |

## Subsystem Ownership

Complete this section before the Week 1 progress report. The manual lists
the three subsystems. Each member owns one. In a group of four, two members
share one. The commit history must agree with this table.

| Subsystem | Owner |
|---|---|
| Sorting (`qsort_asm` and its partition) | Lunele Iven Moscoso |
| Searching (`bsearch_asm`, `gcd_asm`) | Ethan Gapulan |
| Convention and measurement (`sum_range_asm`, the benchmarks) | Marc Raven Sian |

## Quirks and Issues

Complete this section before the Week 3 progress report. The syllabus asks
for documentation of quirks and issues with the complete implementation.
One entry per item. State what happens, what causes it, and what the group
did about it.

### Known issues

- `sum_range_rec` uses one recursive level for each integer from `lo` through `hi`, so stack use grows with `hi - lo + 1`. The tested reentrancy range has 1001 levels and succeeds, but a very large range can exhaust the process stack before returning. For example, `(-1000000000, 1000000000)` has mathematical sum zero, but would require roughly two billion recursive levels; it is not a supported practical input.
- `gcd_depth` is a shared `.bss` diagnostic updated by every `gcd_asm` call. It does not affect the computed GCD, but overlapping or concurrent GCD calls can overwrite each other's depth measurement; unlike `sum_range_asm`, the GCD diagnostic is not reentrant.

### Quirks

- `qsort_inner` uses the required last-element Lomuto pivot, so already sorted and reverse 1000-value inputs take quadratic work and have recursion depth near 1000. Their observed assembly medians (0.359 ms and 0.354 ms) are much higher than the random 1000-value median (0.051 ms).
- `gcd_asm` counts the first call as depth 1. `gcd_depth` is the peak recursion depth for diagnostics, not an intermediate GCD result.
- The starter stubs wrap their bodies in `pusha`/`popa`. `popa` restores all general-purpose registers, including `eax`, so any return value set before it is lost; cdecl callers read the result from `eax`. The implementations removed both instructions and use a normal `enter`/`leave` prologue with explicit saves of only the callee-saved registers each routine uses.
- A passing first-run hostile check on a stub proves very little: a stub that does not use `ebx`, `esi`, or `edi` and does not call anything leaves all sentinels unchanged by accident. The hostile result became meaningful only after the real routines were implemented and their arguments and stack cleanup were exercised.
