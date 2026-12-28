# Executable-test migration inventory

Run an on-demand, read-only audit of a specific Git commit (not the working
tree):

```sh
python3 Scripts/inventory_executable_tests.py --repo . --ref HEAD
python3 Scripts/inventory_executable_tests.py --repo . --ref HEAD --receipts review.json
python3 Scripts/test_inventory_executable_tests.py
```

The deterministic JSON report identifies the exact resolved commit, number of
Swift files scanned, and one record per observed method (or unclassified
wrapper-bearing file). It covers recognizable wrapper references throughout
`Tests/`, excluding fixture/golden directories. It is a conservative lexical
audit, not a Swift parser, test discovery runner, or count of removable tests.
Nested helpers and non-test uses can appear as retained records. Additional
wrapper APIs or unusual Swift syntax may require manual inspection.

* `retain-review`: the wrapper has a non-default or unresolved contract.
  Keep it until its real source/artifact, backend/optimization, ABI, diagnostic
  and execution requirements are independently reviewed.
* `needs-receipt`: a full, unparameterized `@Test` method in the Backend test
  target matches the narrow native default-mode stdout shape. Its Kotlin
  literal or exact `Tests/SharedFixtures/Kotlin/` input and expected stdout are
  hashable; its eligibility is **not** established.
* `receipt-matched`: a supplied receipt matches the report's exact identities
  and all required outcome fields. This is not verification of receipt
  authenticity, review approval, CI success, or an instruction to delete a
  test. Missing, malformed, stale or mismatched receipts cannot promote a
  record. A receipt does not change the source tree.

Each row includes the path, method, starting line, target, whole Swift file
and method SHA-256, observed wrapper names and an initially unverified owner.
For a narrow case, the report also identifies the default artifact-allowed
Native route, default optimization, explicit Swift module name, declared profile
(`compiler-default-unresolved`), separate ABI/diagnostic status fields, exact
Kotlin SHA-256, expected stdout
SHA-256, and a shared fixture path where applicable. Swift interpolation,
unrecognized literal escapes, missing module name, additional assertions/options and empty stdout
are deliberately not accepted as narrow candidates. This report does not
automatically classify compile-reject or ABI/IR/diagnostic tests as portable.
On the reviewed base, `assertKotlinOutput` requires `moduleName`; its
`runCodegenPipeline` initializes `CompilerOptions` without a profile
override, whose declared default is `full`. This does not prove the selected
artifact's identity or profile for any real execution. The report deliberately
records that selection as unresolved.

## Supplied receipts

The optional JSON file is an array. A receipt must contain the matching row's
`id`, `commit`, `method_sha256`, `kotlin_source_sha256` and
`expected_stdout_sha256` and `module_name`. Supply a reviewed owner/evidence reference
(`owner`, not `unverified`), an existing Native differential destination
(`destination`, `destination_sha256`), `backend: "native"`,
`stock_version: "2.4.20"`, `jdk_major: 21`, `compiler_commit` matching
the inventoried commit, a concrete `target_triple` (for Linux hosts, preserve
the exact artifact spelling `x86_64-unknown-linux-gnu` or
`aarch64-unknown-linux-gnu`), and `destination_case` (the name of the mapped
Kotlin function in the destination file), and
`stdlib_profile: "full"` for the reviewed default profile. Supply
SHA-256 identities for the exact
`compiler_sha256`, `stdlib_artifact_sha256`, `stock_compiler_sha256` and
`stock_runtime_sha256`.

Supply all six distinct `runs` records: `lane` is `stock`, `original`, or
`destination`; each has `optimization` 0 and 2, integer `compile_exit: 0` and `exit: 0`,
`case_stdout_sha256` equal to the original fixed stdout hash, and the empty
`stderr_sha256`. The stock runs must carry matching `compiler_sha256` and `runtime_sha256`;
both candidate routes must carry matching `compiler_sha256`,
`target_triple`, `stdlib_profile: "full"`, actual
`stdlib_mode: "artifact"` and exactly matching `stdlib_artifact_sha256`.
Both original runs require the exact original `module_name`.
Both destination records require the matching `destination_case` and
`whole_suite_passed: true`, in addition
to the isolated case output. A source-stdlib route, nonzero exit, missing
case, mismatched hash, duplicate receipt ID, or manifest marked skip-native,
XFAIL or deliberate exit cannot qualify through this narrow contract.

Use actual original and integrated differential executions to produce these
fields; the report never executes Kotlin, selects a compiler, downloads tools,
or manufactures parity evidence. Keep the full real logs and tool/artifact
provenance for reviewer inspection, including the unchanged pre-existing
domain output and CI filters. Re-run inventory against the exact commit after
any source or test change. The existing PR growth advisory remains fast and
unchanged; no test is automatically deleted or disabled.
