# Fuzzing Bug Report: ELF Binary Inspector

## How to Reproduce

```bash
# Needs honggfuzz (hfuzz-clang++ on PATH) and clang with ASan.
./fuzzing/fuzz.sh                 # full campaign, 8 hours (28,800 s)
FUZZ_TIME=60 ./fuzzing/fuzz.sh    # quick check that the build and the fuzzer work
```

The script builds the instrumented target into `fuzzing/build/`, writes new corpus units to `fuzzing/workspace/`,
writes crashes to `fuzzing/crashes/`, and writes the run log to `fuzzing/hfuzz_run.log`. It only uses paths relative to
the script, so it works from a clean checkout.

---

## 1. Fuzzing Setup

### Target selection

The target is the whole `elf_reader` program (`src/main.cpp`, `src/reader.cpp`, `src/report.cpp`), run as
`elf_reader <file>`. All untrusted input enters through that one file, and the code that handles it is in `Reader`:

- `isValidELFFile` checks the magic bytes, class, data encoding and machine type.
- `getElf64_Ehdr` reads the ELF header.
- `getProgramHeaderAt` and `getSectionHeaderAt` find each table entry using offsets from the file
  (`e_phoff + i * e_phentsize`, with overflow checks).
- `resolveSectionName` and `readCString` follow `e_shstrndx` to `.shstrtab` and read names with a length limit.
- `printReport` (`report.cpp`) decodes and formats every field.

Fuzzing the real command-line program, not a separate harness, means the fuzzer tests the same validation order and
error handling that users get. That includes the `try/catch` in `main` and the exit codes 0, 1 and 2.

### Instrumentation

```bash
hfuzz-clang++ -std=c++17 -O1 -g -fsanitize=address -fno-omit-frame-pointer \
    -Iinclude src/*.cpp -o fuzzing/build/elf_reader_hfuzz
```

- **`hfuzz-clang++`** adds honggfuzz's coverage instrumentation (trace-pc-guard edge counters and comparison tracing).
  This gives the fuzzer its coverage feedback. The log reports `guard_nb:1705` instrumented edges.
- **`-fsanitize=address`** catches out-of-bounds reads and writes on the heap, stack and globals, plus use-after-free and
  double free. `-g` and `-fno-omit-frame-pointer` make the stack traces readable.
- **`-O1`** keeps the program fast without optimizing away the paths being checked.
- **ASan options:** `detect_leaks=0:abort_on_error=1:symbolize=1`. `abort_on_error=1` makes every ASan report end in
  `SIGABRT`, which honggfuzz records as a crash. Leak detection was turned off so that a leak on an error-exit path
  would not be counted as a crash (see Limitations).
- **Wrapper:** honggfuzz runs `build/run_quiet.sh <file>`, which `exec`s the target with stdout sent to `/dev/null`.
  Every input produces a full report on stdout, and the wrapper keeps that out of the log. Because `exec` replaces the
  shell process, the target keeps honggfuzz's coverage shared memory, so feedback still works. The edge counts going up
  during the run confirm this. Stderr is not redirected, so ASan output still reaches honggfuzz.

Honggfuzz configuration:

| Setting | Value |
|---|---|
| Mode | Feedback-driven, not persistent: one process per input, file path passed as `___FILE___` |
| Run time | `--run_time 28800` (8 h) |
| Threads | 2 |
| Per-input timeout | 1 s (default) |
| Mutation rate | 5 (default) |
| Maximum input size | 142,312 bytes (set by honggfuzz from the largest seed) |

### Initial corpus design

The 21 seeds in `fuzzing/corpus/` are the input files from the M3 dynamic tests (`dynamic_analysis/tests/`, made by
`generate_inputs.py`). Each one is a known-good ELF64 x86-64 PIE executable, or that file with one field changed. That
gives the fuzzer a valid structure to mutate, plus at least one seed for each check the parser makes:

| Group | Seeds | Path it starts the fuzzer on |
|---|---|---|
| Valid file | `test_base` | Full report: ELF header, all program headers, all named sections |
| Identification checks | `test_bad_magic`, `test_big_endian`, `test_class32`, `test_machine_0x013e` | Each `return false` in `isValidELFFile` (exit 2) |
| Truncation | `test_trunc_ident` (17 B), `test_header_63` (63 B), `test_header_only_64` (64 B), `test_trunc_phdr_table` (242 B), `test_trunc_shdr_table` | Read failures at each stage: ident, header, program table, section table |
| Table counts and sizes | `test_minimum_counts`, `test_maximum_counts`, `test_phentsize_zero`, `test_shentsize_mismatch`, `test_offsets_out_of_range` | Entry-size checks, empty tables, `e_phnum`/`e_shnum` = 65535, offset-overflow checks |
| Section name table | `test_shstrndx_undef`, `test_shstrndx_one_past`, `test_strtab_past_eof`, `test_strtab_size_huge`, `test_name_last_byte`, `test_name_unterminated` | Every branch of `resolveSectionName` and `readCString` |

Because each seed is only a small change from a valid file, the fuzzer starts already able to get past each check,
instead of having to find the ELF magic and header layout on its own.

---

## 2. Fuzzing Results

The full campaign ran on 2026-12-02, starting at 19:04:30 -0700. It ran on the project source with all M3 fixes (D1–D6
in `dynamic_analysis/bug_report.md`). No file under `src/` or `include/` has changed since that run. The complete log is
in `fuzzing/hfuzz_run.log`.

### Fuzzing duration

**28,801 seconds (8 h 0 min 1 s)** of actual fuzzing time. Honggfuzz stopped at the time limit
(`Maximum run time reached, terminating`). It went through all three phases: dry run of the seeds, switch to
feedback-driven mode, and the main feedback-driven loop.

### Execution statistics

Final honggfuzz summary:

```
Summary iterations:5337036 time:28801 speed:185 crashes_count:0 timeout_count:0
new_units_added:356 slowest_unit_ms:297 guard_nb:1705 branch_coverage_percent:31 peak_rss_mb:33
```

| Metric | Value |
|---|---|
| Total executions | **5,337,036** |
| Average speed | 185 executions/s (2 threads) |
| Crashes | **0** |
| Timeouts | **0** |
| New corpus units kept | 356 |
| Slowest input | 297 ms (1 s limit) |
| Instrumented edges (`guard_nb`) | 1,705 |
| Branch coverage | 31% |
| Peak memory | 33 MB |

How coverage grew (the `Cur:` columns in the log are edges / comparisons):

| Point in run | Edges | Comparison features |
|---|---|---|
| First seed | 164 | 13,923 |
| End of dry run (all seeds) | 482 | 38,377 |
| End of campaign | 535 | 42,857 |

The seeds alone reached about 90% of the edges found in the whole campaign. In eight hours, mutation added 53 more
edges and about 4,500 comparison features. Late in the run, new units mostly added only 1 or 2 comparison features.
This shows the campaign had leveled off: the fuzzer was still finding small differences in comparisons, but not new
code.

### Crashes

**No crashes, no timeouts, and no sanitizer reports.** `fuzzing/crashes/` holds no crash inputs, and honggfuzz did not
write a `HONGGFUZZ.REPORT.TXT`. That file is only written when a crash is found.

### Relevant diagnostic evidence

- **Instrumentation was working.** The edge and comparison counts kept rising in phase 3 (from 482/38,377 to
  535/42,857). That would not happen if coverage feedback were not reaching honggfuzz through the wrapper.
- **ASan was working.** The same build flags found nothing in M3, but the M3 canary (`dynamic_analysis/tests/asan_canary.cpp`)
  showed that this compiler setup does report heap overflows. Honggfuzz also printed
  `The 'ASAN_OPTIONS' envar is already set. Not overriding it!`, which confirms that our `abort_on_error=1` setting
  was in use.
- **Malformed inputs were being tested.** Early in phase 3, short inputs (12–72 bytes) kept finding new edges, so the
  truncation and header-validation paths were mutated heavily. Later units were mostly full-size (142,312-byte) files.
- **Harmless warning:** `bfd_check_format('.../run_quiet.sh') failed`. Honggfuzz tries to read constant values from the
  binary it launches, and the wrapper is a shell script, not an ELF file. The only effect is that honggfuzz loses those
  constants for its mutation dictionary.

---

## 3. Root Causes and Fixes

**No defects were confirmed by fuzzing, so no new fixes were made in this milestone.**

### Analysis

The result fits the parser's design and the fixes made earlier:

1. **No input-controlled buffer indexing.** Every read from the file goes through `std::ifstream::read` into a
   fixed-size struct (`Elf64_Ehdr`, `programHeader`, `sectionHeader`), or through `get()` into a `std::string`.
   No offset or size from the file is ever used to index memory. A hostile `e_phoff`, `sh_offset` or `sh_name` can only
   make a seek or read fail, which throws an exception that `main` catches. It cannot cause an out-of-bounds access.
   This is the kind of bug ASan detects, and the design leaves no place for it.
2. **Earlier fixes closed the logic-level issues.** Static analysis added overflow-safe offset checks
   (`e_phoff > maxOffset - relOffset`). M3 added entry-size checks (D2), length-limited `readCString` (D3),
   string-table bounds checks against the file size (D4), the full 16-bit `e_machine` check (D5), and `SHN_UNDEF`
   handling (D6). The fuzzer exercised each of these checks heavily, because there is a seed for each, and none failed.
3. **No unbounded loops or allocations.** Loop counts come from 16-bit fields (`e_phnum`, `e_shnum` ≤ 65,535), and
   `std::vector::reserve` is limited by the same values. This explains 0 timeouts, a slowest input of 297 ms, and a
   33 MB peak memory use. With `test_maximum_counts` (65,535 entries declared in a 142 KB file), the table reads run
   past the end of the file and the read fails cleanly, before any large amount of work is done.

### Verification

There were no crashing inputs, so there was nothing to replay. To check a future crash or fix, rebuild with
`fuzzing/fuzz.sh` and run:

```bash
fuzzing/build/elf_reader_hfuzz fuzzing/crashes/<input>     # should print an error and exit 1, with no ASan report
FUZZ_TIME=600 ./fuzzing/fuzz.sh                             # short re-run starting from the same corpus
```

---

## 4. Limitations

- **31% branch coverage.** About two thirds of the instrumented branches never ran. Many are in the C++ standard
  library and in the string and table formatting code in `report.cpp`. Many `kMachines`, `kSectionTypes` and
  `kSegmentTypes` lookups only hit through a hash table, which coverage does not track per value. Some are in code no
  input file can reach (see the next item).
- **Paths that cannot be reached from a file argument.** The target always gets the input as `argv[1]`, so these paths
  never ran:
  - prompt mode (`std::cin >> filePath`, with no argument)
  - closed or interrupted stdin
  - pipes and other non-seekable inputs
  - directories, missing files and unreadable files ("Failed to open file")

  M3's failure-scenario tests covered these by hand. The fuzzer did not.
- **Mutations limited by large seeds.** 17 of the 21 seeds are the same 142 KB executable. The parser only reads the
  first 64 bytes, the program header table, the section header table and `.shstrtab`. That is a small part of each
  file, so most mutations change bytes that are never read. Honggfuzz also set the maximum input size to 142,312 bytes,
  the size of the largest seed, so inputs could not grow past it. Smaller seeds (header, tables and a short
  `.shstrtab`) would make each run faster and each mutation more useful.
- **Slow execution.** 185 executions/s is low. The cause is that each input needs `fork` plus `exec` of a bash wrapper
  plus `exec` of a fresh ASan process. A persistent-mode harness (`LLVMFuzzerTestOneInput` calling `Reader` on an
  in-memory buffer or a temp file) would probably be 10–100× faster, so it would try far more inputs in the same 8
  hours.
- **Fields that are read but not interpreted.** The parser prints, but never follows, program header
  `p_offset`/`p_filesz` and section `sh_offset`/`sh_size` (other than `.shstrtab`). Changing them only changes printed
  numbers. Symbol tables, dynamic sections, relocations and notes are not parsed, so they were not tested.
- **Narrow format scope.** Inputs that are not ELF64, little-endian and x86-64 are rejected right after the
  identification checks (exit 2). Code for ELF32, big-endian and other machine types does not exist, so none of it was
  tested. Extended section numbering (`e_shnum >= SHN_LORESERVE`, stored in section 0's `sh_size`) is also unsupported
  and was not tested.
- **Sanitizer coverage.** Only ASan was enabled, and leak detection was turned off. Uninitialized reads
  (MemorySanitizer), signed overflow and other undefined behavior (UBSan) were not checked. A leak on an error path
  would have gone unnoticed. Adding `-fsanitize=undefined` and turning `detect_leaks` back on would be a cheap next
  step.
- **Single campaign.** The results come from one 8-hour run on one machine with 2 threads. Fuzzing is random, and a
  longer run, a different random seed or more threads could reach paths this run did not.
