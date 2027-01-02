# Scripts workflow

## Inventory

| Script | CI | Purpose |
|---|---|---|
| `build_lean.sh` | ✓ | Build the Lean parser resource bundled by SwiftPM |
| `check_lean.sh` | ✓ | Run Lean regression checks declared in `lean_checks.tsv` (via `check_lean.py`) |
| `resolve_ci_test_sources.py` | ✓ | Select Swift test sources and shared helpers for the PR FFI gate |
| `check_test_growth.py <base> [head]` | ✓ | Advisory review of newly added simple stdout wrappers, literal KIR presence pins, stdlib opt-in in the FFI smoke file, and net growth of recognizable literal stdlib opt-ins elsewhere. Existing tests are not reported; the runtime FFI guard remains the enforcement mechanism. |
| `swift_test.sh` | ✓ | `swift test` wrapper: parallel defaults, grouped failure summary, golden-update hint, GitHub annotations, crash-signal retry |
| `swift_build.sh` | – | Thin `swift build` wrapper matching `swift_test.sh` flags |
| `shard_swift_tests.sh` | ✓ | Split one slow test target across CI jobs (`--mode dynamic` per-test / `--mode static` per-suite) |
| `diff_kotlinc.sh` | ✓ | Compare `kswiftc` E2E behavior with the real `kotlinc` oracle over compact domain suites |
| `test_all.sh` | ✓ | Run every `Scripts/test_*.sh` regression test and summarize; new `test_*.sh` files are picked up automatically; optional bounded workers via `KSWIFTK_SCRIPT_TEST_JOBS` |
| `merge_lean_domains.py` | – | Plan Lean module consolidation by domain; manual maintenance only |
| `validate_runtime_abi_links.sh` | – | Shorthand for the `RuntimeABIExternalLinkValidationTests` filter |
| `validate_jvm_stdlib.py` | – | Check Kotlin class/member references in repository-built JVM stdlib and consumer JARs; see [JVM stdlib](../docs/jvm-stdlib.md) |
| `lib/common.sh` | (sourced) | Shared Swift script helpers: worker detection, compiler-cache flags, Testing plugin paths |

## Script regression concurrency

`bash Scripts/test_all.sh` runs scripts serially by default, streaming their
output. To use bounded parallel batches for independently isolated regression
scripts, run `KSWIFTK_SCRIPT_TEST_JOBS=4 bash Scripts/test_all.sh`. Parallel
output is buffered per script and printed in discovery order, and every failure
still contributes to the final summary and nonzero exit status. CI keeps the
serial default until measured runner capacity justifies changing it.

## Manual Lean domain consolidation

Run `python3 Scripts/merge_lean_domains.py` from the repository root to print a
plan and write it to `.audit/lean-domain-merge-plan.txt` without changing
sources. Use `--apply` only from a clean worktree after reviewing the plan, then
review the affected imports and Lean bridge changes, and run targeted Lake
builds and Lean source-layout checks. The tool reorganizes source modules; it
is not a build prerequisite or a CI self-test.
Lean warning-as-error policy comes from `Sources/LeanParser/lakefile.toml`.
For ad hoc direct Lean checks instead of Lake builds, pass `-DwarningAsError=true`.

## Lean regression checks

Add an entry to `Scripts/lean_checks.tsv` (tab-separated `<scope>\t<filter>[\t<attr>]`, sorted by scope and filter):

- `ffi` scope runs in both the PR lane (`ci.yml`) and nightly (`nightly-full.yml`).
- `sema` scope runs in `all` and `sema` scopes (`LEAN_CHECK_SCOPE=all|ffi|sema`, default `all`).
- Optional third column for special cases:
  - `oracle=<File.lean>:<ENV_VAR>` generates the oracle from `Tests/Formal/<File.lean>` once per run and exports `<ENV_VAR>`.
  - `env=<KEY>=<VALUE>` isolates checks that require a behavioral flag (such as `KSWIFTK_KIR_VERIFY=1`) into their own `swift test` invocation.

```tsv
ffi	^CompilerCoreTests\.JVMReifiedClonesTests/	oracle=JVMInstructionLengthVectors.lean:KSWIFTK_JVM_INSTRUCTION_LENGTH_VECTORS_ORACLE
ffi	^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels	env=KSWIFTK_KIR_VERIFY=1
ffi	^CompilerCoreFrontendTests\.ExampleParserContractTests/
sema	^CompilerCoreSemaTests\.ExampleIntegrationTests/
```

`check_lean.py` (invoked by `check_lean.sh`) groups checks that share the same environment (and test module under `swiftbuild`) into a single `swift test --filter` invocation, merging additive oracle variables. `LEANCHECK_DRY_RUN=1` prints the computed groups without running anything.

PR and merge-queue CI build the production targets and the Swift files that
contain FFI suites or their helpers. `resolve_ci_test_sources.py` reads the
unfiltered SwiftPM target paths and exclusions and emits the selection as JSON.
With `KSWIFTK_CI_TEST_SOURCES_JSON` set to that output, the post-build FFI check
verifies every filter against the discovered test IDs before executing it.
Leave the variable unset for ordinary local builds and nightly's full suite.
Nightly sets `LEAN_CHECK_VERIFY_DISCOVERY=1` with `--skip-build` to check
each selected manifest filter against the full, already-built test bundle
before running grouped checks. Without this check, a combined filter can
succeed even when one of its constituent filters matches no test.

The test-growth review also recognizes simple positive literal runtime-name
presence assertions in Sema, Core, and Backend tests. This remains an advisory:
ABI contract assertions and RuntimeTests are not targets of the check.

## swift_test.sh

`Scripts/swift_test.sh` wraps `swift test` with parallel execution enabled by default.

For local iteration on a single suite, opt in to focused source selection:

```bash
bash Scripts/swift_test.sh --focused --filter '^CompilerBackendTests\.WasmLEB128Tests/'
bash Scripts/swift_test.sh --focused --filter '^CompilerBackendTests\.CInteropSizeOfSourceOwnershipTests/(sizeOfUsesOrdinaryReifiedDeclaration|sizeOfRejectsNonCVariable)'
```

Place `--focused` first and run from the repository root. It builds only the
selected test sources and their conservative helper closure, with the normal
production targets. Use an exact literal module and suite followed by `/`, with
optional simple method-name prefixes. Ambiguous sources or unsupported filters
fail rather than omitting tests. Do not combine it with `--skip-build`, listing,
explicit test products, other package paths or PR CI source selection. Switching
back to the full test bundle may recompile test sources; normal and PR CI
invocations are unchanged.

- Tune XCTest and Swift Testing workers (including Golden): `SWIFT_TEST_WORKERS=4 bash Scripts/swift_test.sh`
- Tune build jobs: `SWIFT_TEST_BUILD_JOBS=4 bash Scripts/swift_test.sh`
- Cap WMO frontend threads separately from build jobs (explicit native SwiftPM only):
  `SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 SWIFT_TEST_BUILD_JOBS=4 bash Scripts/swift_test.sh`

`SWIFT_FRONTEND_THREADS` is an optional positive integer, supported by
`swift_build.sh`, `build_swift_tests.sh` and normal `swift_test.sh` invocations.
Set the same value for builds and tests (including `--skip-build`) so compiler
flags stay identical. Explicit `-Xswiftc -num-threads -Xswiftc N` takes
precedence. Native SwiftPM's `-j` alone does not limit a WMO frontend's
thread pool; this does not cap process-wide CPU use or test workers.
The swiftbuild engine can override user-supplied `-num-threads`, so the
wrapper rejects the opt-in unless native is explicitly selected. It never
changes build systems automatically. No compiler flags are added by default,
and discovery/listing invocations are unchanged.
- Disable parallel mode: `bash Scripts/swift_test.sh --no-parallel`

Native link tests can also launch a separate release Runtime SwiftPM producer
on a cache miss. Its optional job limit is independent of the outer build and
test settings:

```bash
SWIFT_BUILD_SYSTEM=native KSWIFTK_RUNTIME_BUILD_JOBS=2 bash Scripts/swift_test.sh
```

`KSWIFTK_RUNTIME_BUILD_JOBS` must be an ASCII positive integer (no leading
zero, at most 2147483647). It sets both the nested SwiftPM driver job limit
and WMO frontend thread count. It requires explicit native SwiftPM for the
same reason as `SWIFT_FRONTEND_THREADS`; the nested producer never silently
switches engines. The runtime-specific setting is not inherited from
`SWIFT_TEST_BUILD_JOBS`, `SWIFT_BUILD_JOBS`, or `SWIFT_FRONTEND_THREADS`.
Unset it to preserve the normal Runtime producer invocation. Existing valid
cached Runtime objects can still be reused without building. This is not a
process-wide CPU guarantee. A small cap can make a cold build slower; if
needed, set the separately supported `KSWIFTK_RUNTIME_BUILD_TIMEOUT` in
seconds (default 600). Cache identity, locking and the SwiftPM sandbox are
unchanged.

`SWIFT_TEST_WORKERS` must be a positive integer. Explicit Swift Testing
`--experimental-maximum-parallelization-width` or
`SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH` settings take precedence for
Swift Testing. Without a worker override, the runner keeps its default width.
Limiting workers reduces concurrent CPU load; it does not skip test cases.

For memory-constrained local/CI verification, opt in to a caller-owned memory
budget in MiB and a conservative estimated cost per worker, for example:

```bash
KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=4096 KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB=1536 bash Scripts/swift_test.sh
```

Both settings must be positive integers (up to 999999999); a budget smaller
than one worker is rejected before invoking Swift. The wrappers cap automatic
jobs at the smaller of detected CPU count and the integer budget divided by
the per-worker estimate (or use that budget cap if CPU detection fails).
`swift_build.sh`, `build_swift_tests.sh` and `swift_test.sh` support this opt-in;
Swift Testing also receives the automatic width unless an explicit override or
`--no-parallel` is present. Explicit SwiftPM jobs and existing worker overrides
take precedence, and selected test-target builds honor `SWIFT_TEST_BUILD_JOBS`
(or `SWIFT_BUILD_JOBS` as fallback) in budget mode. The budget is an estimate,
not a global process/memory limit; reserve memory for other jobs and account for
frontend threads and concurrent invocations separately. Without either setting,
the wrappers' previous job and test-width behavior is unchanged.

For a focused test, anchor and escape the module prefix when it is known:

```bash
bash Scripts/swift_test.sh --filter '^CompilerCoreTests\.SuiteName/testName' --no-parallel
```

When `swiftbuild` is selected, the wrapper automatically selects the single
test product for this anchored form. It also detects a toolchain whose default
build system is `swiftbuild`. Ambiguous regexes, unanchored filters, native
builds, and `--skip-build` are left unchanged because narrowing them could omit
tests or select a product that was not built. `SWIFT_TEST_PRODUCT` or an
explicit `--test-product` overrides automatic selection.

If SwiftPM reports that a filtered run matched no tests, the wrapper fails
instead of reporting success. For an existing, up-to-date test build,
`swift test list --skip-build` can show the registered names; it must not be
used as evidence for changes that have not been built.

To reduce Golden and other frontend test CPU time locally, build CompilerCore
with the same debug optimization setting used by CI:

```bash
KSWIFTK_OPTIMIZE_COMPILER_CORE=1 SWIFT_TEST_WORKERS=4 bash Scripts/swift_test.sh --filter Golden
```

This opts CompilerCore into `-O` while keeping the debug build configuration.
It can make stepping through CompilerCore code less direct; omit the setting
when debugging the compiler. Run without `--skip-build` when changing it so
the compiler is rebuilt with the requested optimization level.

If a run crashes with a signal (e.g. `*** Signal 11: ...` / `exited with
unexpected signal code`) and no per-test failure line was parsed, the whole
`swift test` invocation is retried up to 3 times before failing the step.
This targets swift-corelibs-foundation's Linux `Process.run()` races that
`CommandRunner.processLaunchLock` cannot fully close (unrelated threads in
the same xctest process can still mutate the fd table mid-spawn); genuine
test failures are never retried, since they always produce a parsed failure.

When you are iterating on test failures after a successful build, you can also
reuse the existing build products:

```bash
bash Scripts/swift_test.sh --skip-build
```

Normal test builds verify any existing Lean parser resource against the
current source fingerprint before invoking SwiftPM. If a branch switch
leaves a stale parser, run `bash Scripts/build_lean.sh` first. This check
does not require a Lean build for resource-less Runtime-only testing.
With `--skip-build`, use products built after verifying the Lean resources;
CI performs that preflight before building the shared test products.

### macOS toolchain requirement (XCTest)

Testing requires a toolchain that ships XCTest: full Xcode on macOS, or any
Linux Swift toolchain. The macOS **Command Line Tools alone are not enough** —
with `xcode-select` pointing at them, `swift test` first rejects the
auto-added `--num-workers` with a misleading `'--num-workers' is only
supported when testing with XCTest` (independent of `--filter`), and test
files importing XCTest cannot build at all. `swift_test.sh` probes the active
toolchain (`xcrun --find xctest`) and fails fast with instructions. Fix
either way:

```bash
sudo xcode-select -s /Applications/Xcode.app
# or per-invocation:
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash Scripts/swift_test.sh ...
```

## Runtime ABI link validation

Validate compiler runtime link names against `RuntimeABISpec`:

```bash
bash Scripts/validate_runtime_abi_links.sh
```

## Golden update workflow

1. Run only the affected golden suite without updating fixtures. For example,
   for a Sema change:

```bash
bash Scripts/swift_test.sh --filter CompilerCoreTests.GoldenSemaGoldenTests/matchesGolden
```

2. Review differences:

```bash
git diff -- Tests/CompilerCoreTests/GoldenCases
```

3. If the change is intentional, update the same affected suite
   (the `-swift-version` flags match the CI language mode):

```bash
UPDATE_GOLDEN=1 bash Scripts/swift_test.sh --filter CompilerCoreTests.GoldenSemaGoldenTests/matchesGolden -Xswiftc -swift-version -Xswiftc 6
```

4. Re-review fixture changes and ensure only intended files changed:

```bash
git status --short
git diff -- Tests/CompilerCoreTests/GoldenCases
```

5. Re-run the affected golden suite with the CI language mode and any focused
   regression tests needed for the change. Run an individual kotlinc diff case
   when parity is relevant. The full test and diff suites belong in CI unless
   explicitly requested or needed to reproduce a CI failure. Use the Lexer,
   Parser, Sema, or Diagnostics suite type name appropriate to the change; the
   full `--filter Golden` is for changes spanning multiple suites.

### Golden stability (after harness / concurrency changes)

Golden tests run each case in a dedicated worker process so `swift test --parallel` can fan them out safely. To sanity-check flakiness after harness changes, run the filter twice (or more):

```bash
bash Scripts/swift_test.sh --filter Golden
bash Scripts/swift_test.sh --filter Golden
```

## kotlinc E2E diff

`Scripts/diff_cases/` contains language-domain suites. Each normal `.kt` file
runs independent `caseXxx()` functions from `main()`. Single-result cases print
one `[case_name] <result>` line; retained multi-observation bug reproductions
print `[case_name]` before their output. `compile_fail/` has one invalid
program per file; it passes when both compilers reject it. The runner compares
compile acceptance, process exit code, and stdout. It does not compare
compiler diagnostics or use committed expected-output snapshots.

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/calls_generics.kt
```

The default backend is native. `DIFF_BACKEND=jvm` runs suites marked
`// DIFF_JVM`; `DIFF_BACKEND=wasm` runs `// DIFF_WASM` cases. The JVM lane
checks collection and sequence behavior, numeric boxing, erased interface
dispatch, and JVM bug reproductions. The native lane also covers Java interop.
WASM checks unsigned progression boundaries and `IntArray.joinToString` output.
`// XFAIL: reason` allows only a stdout mismatch when both programs compile and
exit successfully; matching output reports XPASS and fails the run.
Catch expected exceptions in Kotlin and print the exception class in the case
result so the comparison stays on program output.

Nightly CI pins Kotlin 2.4.20 and JDK 21. The two coroutine suites use the
checksum-verified kotlinx-coroutines 1.11.0 JVM jar, cached under `.build/`.
The candidate stdlib is built once per runner invocation, or supplied through
`DIFF_STDLIB_LIBRARY`, `DIFF_JVM_STDLIB_JAR`, or `DIFF_WASM_STDLIB`.
For repeated local native runs, build an artifact once with the exact
candidate compiler and its bundled resources, then pass the same explicit
path on subsequent runs:

```bash
"$KSWIFTC" --stdlib-only --emit library -o "$scratch/KSwiftKStdlib.kklib"
DIFF_STDLIB_LIBRARY="$scratch/KSwiftKStdlib.kklib" bash Scripts/diff_kotlinc.sh Scripts/diff_cases
```

Use a fresh output path whenever the compiler, its bundled resources,
toolchain, or relevant build settings change. Nightly provides the artifact
paired with its compiler in the same verified archive.
`DIFF_KSWIFTC_FLAGS`, `DIFF_COMPILE_TIMEOUT`, and `DIFF_RUN_TIMEOUT` configure
candidate flags and process timeouts.
For explicit JVM optimization, set `DIFF_JVM_OPTIMIZATION=O0` or
`DIFF_JVM_OPTIMIZATION=O2` with `DIFF_BACKEND=jvm`. This selects the
[four-way class and JAR profiles](diff_cases/README.md#jvm-optimization-parity)
and requires fixed compiler flags and classpaths. Leave the setting unset to
run every JVM profile at its existing default.

To verify a source-backed Native case independently of cached/fresh artifacts,
opt in with `DIFF_NATIVE_STDLIB_MODE=source`. The runner uses
`--stdlib-from-source` for each candidate compile, does not build or discover a
default stdlib artifact, and rejects `DIFF_STDLIB_LIBRARY` and conflicting
stdlib options in `DIFF_KSWIFTC_FLAGS`. The default remains `artifact`, and
this mode is Native-only. For example, reuse the exact BUG-214 SharedFixture
and original module identity without duplicating the Swift ABI/diagnostic test:

```bash
for opt in O0 O2; do
  DIFF_NATIVE_STDLIB_MODE=source DIFF_KSWIFTC_FLAGS="-$opt -m Bug214PairTripleDoubleABI" \
    bash Scripts/diff_kotlinc.sh Tests/SharedFixtures/Kotlin/bug_214_pair_double.kt || exit
done
```

The same fixture is expected to print `1.0` three times and then
`[1, s, 1.0]`. This is an opt-in parity command, not a claim of equivalence
to the original Swift test or the cached/fresh artifact lanes.

For a single Native input, `DIFF_NATIVE_EXPECT_STDOUT=path/to/file.expected`
requires both executables to exit 0, write no stderr and match the file byte
for byte, including line endings. To check the two shared anonymous object
capture fixtures, use a release compiler paired with its fresh Native library.

```bash
for opt in O0 O2; do
  KSWIFTC="$release_bin_dir/kswiftc" DIFF_STDLIB_LIBRARY="$release_bin_dir/KSwiftKStdlib.kklib" \
    bash Scripts/diff_native_anonymous_object_outer_run.sh "$opt" || exit
done
```

Nightly runs these commands sequentially on a dedicated Native matrix row.
The script compiles both fixtures as `AnonymousObjectOuterRun` with the supplied
artifact, then clears artifact overrides and recompiles both from source.
Artifact runs allow 900 seconds per compile and 10 seconds per executable.
Source runs allow 2100 seconds per compile at O0 and 4200 at O2, with 60 seconds
per executable. A positive `DIFF_COMPILE_TIMEOUT` overrides the compile limit
in both modes. GNU `timeout` or `gtimeout` is required.

Keep `StdlibArtifactRegressionTests.testAnonymousObjectOuterRun` for now.
The debug test builds its own stdlib artifact, drives the compiler phases
in process and enforces a 10-second execution limit in both modes. The release
CLI also handles diagnostics separately from that test harness.

For repeated local Native runs with spare memory/CPU, set
`DIFF_PARALLEL_NATIVE_COMPILE=1` to overlap the independent official and
candidate compiles for each ordinary execution case. Both compilers still run
once with their original timeout and flags, and program execution/comparison
remains sequential. The default is 0 (sequential); compile-fail, JVM and Wasm
lanes remain sequential to preserve their existing contracts. No results are
cached or reused across compiler invocations.

## CI test sharding

`shard_swift_tests.sh` splits one test target across several CI jobs. XCTest
and Swift Testing targets can shard documented test specifiers per method (`--mode dynamic`,
backed by `swift test list`); targets that cannot be listed reliably can shard
per-suite with source-estimated test weights (`--mode static`, backed by source
scanning). Dynamic mode can exclude suites that need separate execution:

```bash
bash Scripts/shard_swift_tests.sh --mode dynamic --list-filter '^CompilerBackendTests\.' \
  --shard-index 0 --shard-count 6
bash Scripts/shard_swift_tests.sh --mode dynamic --list-filter '^CompilerCore(Frontend|Sema|KIRLowering)?Tests\.' \
  --list-exclude '^CompilerCoreTests\.(FrontendParallelBenchmarkTests|SmokeTests)/' \
  --target-prefix CompilerCoreTests \
  --shard-index 0 --shard-count 6
# RuntimeTests is one test target, with separate Nightly execution cohorts.
bash Scripts/shard_swift_tests.sh --mode static --require-matches --tests-dir Tests/RuntimeTests \
  --exclude-subdirectory Parallel --target-prefix RuntimeTests -- --no-parallel
bash Scripts/shard_swift_tests.sh --mode static --require-matches --tests-dir Tests/RuntimeTests/Parallel \
  --target-prefix RuntimeTests
```

### Record a reproducible Native stdlib benchmark

`benchmark_native_stdlib.py` is a manual measurement tool, not a CI gate or a
replacement for the existing producer. Use the compiler binary and its **actual**
resource files (a macOS bundle's `Contents/Resources`, or the equivalent Linux
SwiftPM resource directory). For example:

```bash
python3 Scripts/benchmark_native_stdlib.py \
  --compiler "$KSWIFTC" --compiler-revision "$(git rev-parse HEAD)" \
  --compiler-build release --package-root "$PWD" \
  --stdlib-root "$COMPILER_RESOURCES/Stdlib" \
  --lean-library "$COMPILER_LEAN_LIBRARY" \
  --profile full --jobs 8 --opt O0 \
  --output-dir "$SCRATCH/native-j8-serial-codegen"
```

Use the revision of the **binary**, not automatically the checkout revision
if reusing a binary from a different checkout. The compiler, declared stdlib
source tree and Lean library are hashed; the declared resource paths must
belong to the supplied compiler. This is input provenance, not an inspection
of dynamically loaded libraries. Specify `--llvm-library` if overriding LLVM
discovery (including when `KSWIFTK_LLVM_DYLIB` is already set). Otherwise LLVM
discovery is left to the compiler.

Each run creates a previously nonexistent directory, with `receipt.json`,
`stdout.log`, `stderr.log`, a fresh runtime cache, and the measured artifact.
The tool does not remove pre-existing files or caches. Use
`--warm-runtime-cache PATH` deliberately to reuse an existing runtime cache.
Explicit warm-cache runs record deterministic initial and final content
identities outside the child timing interval, including regular file bytes,
relative file/directory names and contained symlink targets. An empty explicit
cache is recorded as empty, not proof of a warm cache hit. A successful producer
may legitimately populate or change its cache; those snapshots must not be
treated as the same initial warm state merely because the path matches.
Missing, escaping, dangling, special-file or observably changing cache entries
cannot establish a snapshot. A failed final snapshot retains the measured
receipt but cannot establish a successful warm-cache measurement. It does not
clear, lock or synchronize the cache; use an isolated cache without concurrent
writers. The fresh-only comparator and fresh receipt shape are unchanged.
Fresh runtime cache does not mean cold OS page cache; it also does not clear
unrelated process or system caches. Explicit-jobs runs disable incremental
compilation. The `--cli-default` mode preserves the packaged producer CLI
defaults (including its default incremental policy) and is recorded separately.
A failed compile retains its entry and exit status in the receipt; a zero exit
without an artifact (or without phase timing when requested) is not reported
as a successful measurement.

A successful Native producer receipt also records `artifact_tree_identity`:
a versioned SHA-256 snapshot of all regular file contents and relative
file/directory names inside the generated `.kklib`, calculated after the child
timing interval. It retains the existing manifest-only `artifact_identity`
for the timing comparator. Symlink/special-file artifacts cannot produce a
successful full-tree snapshot. To check whether the artifact next to an
existing receipt still matches that snapshot:

```bash
python3 Scripts/verify_native_stdlib_artifact.py "$SCRATCH/native-j8-serial-codegen/receipt.json"
```

Legacy manifest-only receipts are not full-tree evidence. A matching snapshot
does not prove manifest schema validity, external link inputs, actual loader
identity, or product parity. `product_validation: not-run` precisely
distinguishes the measurement from independent source/fresh artifact O0/O2
consumer validation.

For a small instrumentation check without building the stdlib, use the same
explicit-jobs arguments with `--fixture path/to/small.kt`; this emits KIR without stdlib and
enables the stdlib-build prohibition. To compare against the existing packaged
producer, leave `--codegen-parallel` off; add it for the explicitly parallel
Native backend. For a controlled compiler invocation with an independent
Native function-body worker cap, pass `-Xfrontend jobs=8 -Xfrontend codegen-parallel
-Xfrontend codegen-jobs=2`. The effective cap is the smaller of the frontend
worker count and the first valid positive cap; a cap alone does not enable
parallel emission, and a cap of 1 selects serial emission. Partitioned object
emission still schedules its separate primary-globals task, and the instruction
budget can produce more object partitions than the worker count. The cap does
not change Lex/Parse/BuildAST or Sema worker counts. In the benchmark recorder,
use `--jobs 8 --codegen-parallel --codegen-jobs 2` with a compiler that supports
`codegen-jobs=N`. The recorder requires explicit jobs and parallel opt-in for
a cap, preserves the exact argv, and records `codegen_jobs_requested` and
`codegen_jobs_effective` (the configured limit, not measured worker concurrency).
Omitting the cap preserves the existing serial or uncapped parallel command;
`--cli-default` continues to preserve the packaged producer flags.

The recorder additionally captures visible CPU affinity, physical memory,
readable cgroup-v2 ancestor ceilings, resource limits and available output
filesystem capacity. Missing controls are explicitly unavailable; visible
memory and disk availability are not guaranteed process capacity or quotas.
Opt in with `--sample-child-rss` to sample the known producer child tree on
supported Linux hosts. The recorder reads only that child's process metadata
and the descendants reported by its task children interface, never scans all
host processes or changes their signals/cgroups. RSS is sampled with a 50 ms delay between scans;
summing process RSS double-counts shared pages and can miss short-lived or
reparented descendants. It is not an exact simultaneous physical-memory
peak. Unsupported hosts/interfaces report unavailable, not a fabricated
aggregate; the existing wait4 peak/exit/accounting remain separate. Use the
same sampling configuration and availability for compared runs (recorded in
host identity).

The frontend worker count is explicit; `--sema-serial` disables
eligible Sema workers, but Lex/Parse are not controlled by that flag. Use
`--no-phase-timing` for an otherwise identical untimed comparison. The phase
summary is saved verbatim in stderr; nested/accumulated subphases overlap and
must not be summed as independent wall times. Whole-process wall time includes
work outside the driver's phase timer. CPU and peak RSS use the child resource
usage (RSS normalized to bytes on macOS/Linux); peak RSS is the maximum
process RSS, not a sum of simultaneously live process RSS.

For timed Native stdlib producer runs, `timing_valid` additionally records
whether the complete top-level phase table and total pass the same strict
parser used by the matched comparator. A header alone
(`phase_summary_present`) does not make the measurement successful. Invalid
timing retains the original child exit status, process metrics and error
receipt, but does not establish a successful timed producer. For untimed
runs or shorter KIR fixture smoke runs, `timing_valid` is null (the full
Native producer phase-table check is not applicable).

Compare repeated successful runs on the same host/runner and same revision,
compiler build, resource hashes, target/profile, optimization, cache condition
and jobs. Report wall/user/system CPU and peak RSS alongside phase timings.
Do not compare failed producers, different machine types, or mixed release/debug
binaries as an optimization result. The tool deliberately does not dump the
process environment or credentials.

Aggregate at least three completed matched serial/capped observations, with
alternating run order to help reduce ordering effects. The pair arguments
always place the serial receipt first and capped receipt second, regardless
of their actual execution order:

```bash
python3 Scripts/aggregate_native_codegen_benchmarks.py \
  --pair serial-first "$SCRATCH/a1/receipt.json" "$SCRATCH/b1/receipt.json" \
  --pair capped-first "$SCRATCH/a2/receipt.json" "$SCRATCH/b2/receipt.json" \
  --pair serial-first "$SCRATCH/a3/receipt.json" "$SCRATCH/b3/receipt.json"
```

Each pair must pass the existing strict comparator, all pairs must use the
same recorded controls and phase sets, and no receipt, log, output directory
or fresh cache identity may be reused. Reports include serial/capped
median/min/max for process metrics and top-level phases and the distribution
of **paired** percentage changes (not a ratio of medians). Undefined changes
with a zero serial denominator are excluded from that percentage distribution
and the count is reported. Run order is caller-declared: receipt files do not
prove chronology, host load, actual loader identity, product equivalence or
causal speedup. Cross-revision comparisons are separate.

For the existing Nightly Full Verification workflow, the manual
`native_stdlib_benchmark` input defaults to **off**. Scheduled and ordinary
manual runs retain the existing packaged Native and Wasm producer commands.
Select one of the measurement modes only when an extra full Native build is
wanted: `cli-default-timed`, `cli-default-untimed`, `jobs8-timed`, or
`jobs8-codegen-parallel-timed`, or `jobs8-codegen2-timed`. The last mode
keeps eight frontend jobs and explicitly caps Native function-body workers
at two; the separate primary-globals task is unchanged. It supplies the
explicit cap required by the serial/capped receipt comparator. Compare it to
`jobs8-timed` only when all recorded inputs match, including an explicit
LLVM library identity and the same host; it is not an automatic A/B run.
The two CLI-default modes add no explicit
jobs, profile, optimization or incremental flags to the normal producer
arguments; timing (if selected), output directory and fresh runtime cache are
the deliberate differences. The explicit-jobs modes are separate experiments,
not the same as the existing packaged step. The optional Native-only measurement
uses the already-built, unstripped release compiler and actual adjacent
resources before release archive packaging; it does not measure Wasm and can
add substantial runtime. The measurement's failure is recorded in the step
summary but does not suppress the regular packaging or other verification.
Only receipt/stdout/stderr are uploaded in the separate
`native-stdlib-benchmark-<run>-<attempt>` artifact, not the full producer
archive. An optional measurement failure is not a successful timing result.


## Recover a Nightly release bundle after a VM reset

Download the `kswiftc-release-<run-id>` artifact from the trusted repository's
Nightly run. Check the run's successful status and the exact verification jobs
needed for your task separately: the release identity receipt records producer
content, not passing differential tests. Receipts and archives have the existing
30-day retention. Older artifacts without a receipt cannot use this verifier.

From the checkout corresponding to the requested source revision, with the
three files in one directory, verify before extracting:

```bash
python3 Scripts/release_artifact_identity.py verify \
  --directory /path/to/download \
  --revision <full-commit-sha> --run-id <run-id> --run-attempt <attempt>
mkdir /path/to/fresh-extraction
tar -I zstd -xf /path/to/download/kswiftc-release.tar.zst -C /path/to/fresh-extraction
python3 Scripts/release_artifact_identity.py verify \
  --directory /path/to/download \
  --revision <full-commit-sha> --run-id <run-id> --run-attempt <attempt> \
  --payload /path/to/fresh-extraction
```

The receipt binds archive bytes, compiler, bundled Lean library, stdlib source
resources and both complete Native/Wasm stdlib trees to the producer's exact
revision and run attempt. The archive hash also covers the remaining packaged
runtime/build files. It records host/libc, Swift target, actual tool executable
hashes and versions, Swift dynamic runtime libraries, and the external LLVM
library. Add `--llvm-library "$KSWIFTK_LLVM_DYLIB"` to verification to require
the exact producer environment as well; missing/mismatching tools or host
identity fail closed. Content verification alone never establishes runtime
compatibility, nor does it authorize using an untrusted or unrelated CI
artifact. A receipt from the same untrusted source as an archive is not a
signature. No cache hit or verified receipt skips a required test.
