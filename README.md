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

`bsearch_asm` searches a sorted array of 32-bit integers recursively and
returns the matching index or `-1` when the key is absent. It treats `n`
as a count and starts at the inclusive range `lo = 0`, `hi = n - 1`, so an
empty array is handled before indexing the array.

`gcd_asm` computes Euclid's greatest common divisor recursively for
nonnegative operands. It also reports the greatest recursion depth of the
most recent call through the exported `gcd_depth` integer in `.bss`.

#### Registers we preserve and why

The cdecl convention divides registers into two groups. `ebx`, `esi`, `edi`, and `ebp` are callee-saved: a called routine that uses them must restore their incoming values before returning. `eax`, `ecx`, and `edx` are caller-saved, so the caller cannot assume that a call preserves them.

`sum_range_asm` and `sum_range_rec` use only caller-saved registers and do not save `ebx`, `esi`, or `edi`; `enter` and `leave` manage `ebp` for the cdecl frame. The sort routine uses `ebx`, `esi`, and `edi` to retain the array, bounds, and partition state through recursive calls: `qsort_inner` and `partition` push those registers on entry and pop `edi`, `esi`, then `ebx` before returning. This preservation matters for recursion because `qsort_inner` is also a caller: a clobbered `esi` would lose the outer call's array base and could make later swaps use the wrong address.

The final binary search is also explicit about its callee-saved registers. `bsearch_recursive` saves and restores `ebx`, `esi`, and `edi`, which hold `lo`, the array pointer, and `hi` while it recurses; the C-facing `bsearch_asm` itself does not use those registers. The final GCD helper saves and restores `ebx` and `esi`, holding `a` and `b`; `_gcd_asm` calls `gcd_recursive` and only that helper needs the two explicit pushes and pops. Neither search nor GCD uses `edi` in the implementation.

The hostile probe places sentinels in `ebx`, `esi`, and `edi`, calls each routine, and compares the registers afterward. It also compares `esp` to detect a forgotten argument cleanup or an extra pop. A sentinel mismatch means the routine clobbered a callee-saved register, while a nonzero stack offset means cdecl stack balance was violated; changing `ebp` can invalidate the caller's frame and is also a failure.

#### Argument passing under cdecl

Under cdecl, the caller pushes function arguments from right to left, and `call` pushes the return address after the arguments. After `enter 0,0`, `[ebp+8]` contains the first argument, `[ebp+12]` contains the second, and additional arguments continue at the next four-byte offsets. Integer or pointer results are returned in `eax`. The caller is responsible for removing pushed arguments after the call, typically with `add esp, 4*n` for `n` arguments.

The C-facing routines follow cdecl, but their internal recursive helpers use documented conventions of their own. `sum_range_rec` receives `lo` and `hi` at `[ebp+8]` and `[ebp+12]`, returns the sum in `eax`, and expects its caller to remove both arguments with `add esp, 8`. Likewise, `qsort_inner` and `partition` use stack arguments and return values according to their comments, and every caller removes the exact number of arguments it pushed.

### Solution architecture

#### Why sum_range_asm is reentrant

Reentrant code can overlap another invocation of itself while keeping each call's arguments and partial results separate. `sum_range_asm` does not write either `.data` or `.bss`, so it has no shared total or other mutable static state. The C-facing wrapper gets `lo` and `hi` from its own frame, calls `_bench_callback` exactly once before recursion, and then each call to `sum_range_rec` receives a separate pair of stack arguments and has a separate frame for the saved frame pointer, return address, and lower-lo/hi values.

Recursion and reentrancy are related only in that both involve nested calls; they are not the same property. A recursive routine can still be non-reentrant if it updates one shared variable. In the non-reentrant example, a single `.bss` total is reset by the outer call, the callback starts the nested call, and the nested call leaves 5050 in that shared location. The outer call then adds the 1-to-1000 sum and returns 505550 instead of 500500; checking only the nested result would miss the outer corruption.

#### Search and GCD (`search.asm`, `util.asm`)

`bsearch_asm` is the cdecl entry point in `search.asm`. It converts `n`
into the initial inclusive bounds and calls `bsearch_recursive`. That
helper receives `(arr, lo, hi, key)`, uses a fresh stack frame for every
range, and preserves `ebx`, `esi`, and `edi`. It uses signed comparisons
so negative array values compare correctly. The absent-key base case
returns `-1`; a matched element returns its index in `eax`.

The midpoint is computed as `lo + (hi - lo) / 2`, with the lower and upper
halves halved using shifts after the `lo > hi` base case. This avoids
overflow that `(lo + hi) / 2` can produce for large indices. `shr` is
safe here because both bounds are reached in the nonnegative difference
case.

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

Measurements will be recorded by Marc after the sort is available in the benchmark environment. The report must name Marc as runner and identify one machine, its OS and compiler, and the short git hash of the sort revision used. Timings from different machines or C libraries cannot be combined, and a ratio is valid only when the corresponding run reports `Match: YES`; Marc will collect five runs per file and use the median, not the fastest run.

| Input | n | qsort_asm (ms) | C qsort (ms) | Ratio (asm/C), median of 5 |
|---|---|---|---|---|
| random1000.txt | 1000 | pending measurement | pending measurement | pending measurement |
| sorted1000.txt | 1000 | pending measurement | pending measurement | pending measurement |
| reverse1000.txt | 1000 | pending measurement | pending measurement | pending measurement |
| duplicates.txt | 500 | pending measurement | pending measurement | pending measurement |
| identical.txt | 100 | pending measurement | pending measurement | pending measurement |

#### Worst case

The worst case cannot be named from the preliminary single-run figures without doing Marc's five-run measurement on one machine. Lomuto partitioning with the last element as pivot predicts three vulnerable inputs: sorted data gives a `n-1:0` split because the pivot is the maximum, reverse data gives the same kind of split because the pivot is the minimum, and identical data gives it because every element equals the pivot. At `n=1000`, those splits make roughly `1000 * 999 / 2`, or about 500,000 comparisons. A balanced partition makes about `n log2(n)`, roughly 10,000 comparisons, so the imbalance can cost about 50 times more work.

Before stating why any two ratios differ, Marc must compare their absolute assembly and C timings. `bench` computes the ratio as assembly time divided by C qsort time, so a larger ratio can come from faster C behavior or slower assembly behavior. It is not valid to infer the assembly cost from the ratio alone.

#### One improvement

A median-of-three pivot is a specific improvement that would compare and select a pivot nearer the median of the first, middle, and last elements. It should reduce the bad splits for sorted and reverse input and bring both closer to the random case. It may add comparison and swap overhead, but the estimate is based on reducing roughly 500,000 Lomuto comparisons toward roughly 10,000 on a balanced partition, roughly a 50-times reduction minus pivot-selection overhead. It will not fix identical input: if all keys are equal, every median candidate is equal and a standard two-way Lomuto partition can still produce a `n-1:0` split. A three-way partition that separates less-than, equal, and greater-than keys would address identical values, although it would be a separate implementation.

### Timeline

The recorded git dates show that Lunele's sort implementation was merged on November 19, 2026. Marc's README scaffold was committed on November 28, followed on November 29 by the reentrant sum implementation and frame-documentation commit. Ethan committed the binary-search implementation on December 6 and the GCD implementation on December 6; the integrated Ethan branch and Marc PR merges reached `main` on December 8.

| Week | Goal | Owner |
|---|---|---|
| 1, Nov 19-29 | Sort implementation merged; subsystem ownership documented; sum-range scaffold, implementation, and frame comments completed | Lunele Iven Moscoso / Marc Raven Sian |
| 2, Nov 30-Dec 6 | Convention and reentrancy README work; binary search and GCD implementations committed | Marc Raven Sian / Ethan Gapulan |
| 3, Dec 7-8 | Teammate branches merged; remaining README work and final integrated checks | All members |
| 4 | Defense rehearsal and delivery before the December 9 course cutoff | All members |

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

One implementation quirk is the starter's `pusha`/`popa` stub. `popa` restores all general-purpose registers, including `eax`, but cdecl callers expect the integer return value in `eax` after the callee returns. Marc's implementation therefore removed both instructions and used only a normal `enter`/`leave` prologue plus explicit stack cleanup.

A passing first-run hostile check on a stub also proves very little: a stub that does not use `ebx`, `esi`, or `edi` and does not call anything leaves all sentinels unchanged accidentally. The hostile result becomes meaningful only after the real routine is implemented and its arguments and stack cleanup are exercised.

Complete this section before the Week 3 progress report. The syllabus asks
for documentation of quirks and issues with the complete implementation.
One entry per item. State what happens, what causes it, and what the group
did about it.

### Known issues

- No search or GCD correctness issues are known in the implemented test
  cases.

### Quirks

- `bsearch_asm` returns `-1` for an empty array and for keys outside or
  between the sorted values.
- `gcd_asm` counts the first call as depth 1. The depth is a diagnostic
  peak, not a GCD intermediate result.
