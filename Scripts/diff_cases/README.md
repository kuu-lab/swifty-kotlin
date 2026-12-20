# kotlinc E2E suites

Each root `.kt` file is a small domain suite. Keep interacting behavior together
in `fun caseXxx()` functions and call them from `main()`. Single-result cases
print one `[case_name] <result>` line. Retained multi-observation bug cases
print `[case_name]` before their output. `kotlinc` is the reference: the runner
compares compilation, process exit code, and stdout. Catch expected exceptions
in Kotlin and print the exception class as part of the case result.

`compile_fail/` contains one invalid program per file. A case passes only when
both `kotlinc` and `kswiftc` exit nonzero; diagnostic text and locations are not
compared.

Run the native lane or one suite:

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/calls_generics.kt
```

`collections_jvm.kt`, `interfaces_value_classes.kt`, `strings_numbers.kt`,
`sequences_jvm.kt`, and `bug_regressions_jvm.kt` opt into the JVM lane.
`unsigned_progressions.kt` and `collections_wasm.kt` opt into the WASM lane. A
header `// XFAIL: reason` allows only a successful-run stdout mismatch; matching
output reports XPASS and fails the run. Use it only for a tracked difference
and remove it when the case matches `kotlinc`. The same backend markers apply
to single-file runs. Nightly CI uses Kotlin 2.4.20 with JDK 21.

Suites migrated from Swift's `runRuntimeParity` can opt in with
`// DIFF_JVM_RUNTIME_PARITY: class` (or `jar` for former jar-mode tests),
alongside the usual JVM and native-skip markers. Use one default-package
source with one `main`, the default JVM facade, and no extra classpath
dependencies. Both compilers' artifacts run against both official
and self-hosted stdlib, with zero exit status, empty stderr and exact stdout
parity required. Keep fixed case contracts as Kotlin assertions and do not use
`XFAIL` for this mode. Ordinary JVM suites keep their existing runner path.

### Sharing Nightly reference results

Generate ordinary reference results once for the union of the native, JVM,
and Wasm lanes (using the same pinned Kotlin and Java as Nightly):

```sh
DIFF_WRITE_ORACLE_DIR=/tmp/kotlinc-oracles \
  DIFF_COMPILE_TIMEOUT=600 DIFF_RUN_TIMEOUT=60 \
  bash Scripts/diff_kotlinc.sh Scripts/diff_cases
DIFF_READ_ORACLE_DIR=/tmp/kotlinc-oracles \
  bash Scripts/diff_kotlinc.sh Scripts/diff_cases
```

Use a fresh directory for generation. Reading requires a matching result for
every selected ordinary case, rather than falling back to a different Kotlin
installation. The producer does not invoke `kswiftc`. The reference artifact
holds only data, not executable JARs. The opt-in JVM runtime-parity cases
still compare all four producer/runtime combinations in the JVM lane; these
require the Kotlin compiler and use no shared reference artifact. For custom
`KOTLINC_CLASSPATH`, use the usual direct comparison without an oracle.
