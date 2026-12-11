# kotlinc E2E suites

Each root `.kt` file is a small domain suite. Keep interacting behavior together
in `fun caseXxx()` functions and print one `[case_name] <result>` line per case
from `main()`. `kotlinc` is the reference: the runner compares compilation,
process exit code, and stdout. Catch expected exceptions in Kotlin and print the
exception class as part of the case result.

`compile_fail/` contains one invalid program per file. A case passes only when
both `kotlinc` and `kswiftc` exit nonzero; diagnostic text and locations are not
compared.

Run the native lane or one suite:

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/calls_generics.kt
```

`java_interop.kt` is marked for the JVM backend. `unsigned_progressions.kt` is
checked by the WASM lane. The same markers apply to single-file runs.
Nightly CI uses Kotlin 2.4.20 with JDK 21.
