# kotlinc E2E suites

Prefer existing shared domain suites for new and migrated cases. PR review emits
an advisory for new ordinary root files of at most 65 lines; explicit backend
or special execution contracts and compile-failure fixtures are not included.
This is a review prompt, not a suite-count limit.
Keep interacting behavior together
in `fun caseXxx()` functions and call them from `main()`. Single-result cases
print one `[case_name] <result>` line. Retained multi-observation bug cases
print `[case_name]` before their output. `kotlinc` is the reference: the runner
compares compilation, process exit code, and stdout. Catch expected exceptions
in Kotlin and print the exception class as part of the case result.

Keep Java Stream cases together in `java_streams.kt`; other Java API
interop remains in `java_interop.kt`. Do not create separate per-regression
stream files.

Runtime cases must exit zero on both implementations as well as match stdout.
For a test whose purpose is to exit deliberately, use `// DIFF_EXPECT_EXIT: N`
in the first eight lines; both implementations must exit with that exact
status (1–123). Do not use it with `compile_fail/`, `XFAIL`, or strict JVM runtime
parity. A matching crash or timeout is not a passing success case.
The Node WASI runner returns status 125 for instantiation/start failures or
guest traps, distinct from a deliberate WASI exit status (including 1).

Use `// DIFF_EXPECT_STDERR_EMPTY` in the first eight lines only when a
runtime case also requires silence on standard error. Both implementations
must produce zero stderr bytes, independently of matching stdout and exit
status. Unmarked cases retain the existing stdout-only contract. This marker
is not used with `compile_fail/`, `XFAIL`, or strict JVM runtime parity
(which already defines its own stderr contract).

`compile_fail/` contains one invalid program per file. A case passes only when
both `kotlinc` and `kswiftc` return their compilation-error status (1). Timeouts,
signal terminations, tool-launch failures and other exit codes are failures,
not expected source rejections. Diagnostic text and locations are not compared.

`collection_views.kt` groups Native collection copies versus live views, reversal,
subList mutation and view type/exception contracts. Keep these together rather
than creating individual view-regression files.

Run the native lane or one suite:

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases
# One scalar atomics domain (Int/Long/Boolean/Reference), not one file per case.
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/atomics.kt
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/calls_generics.kt
```

`collection_rendering.kt` owns Native collection rendering, element string
dispatch, self-reference handling, and the related joinTo/joinToString APIs.
Keep the domain together rather than adding per-regression files.

`collections_jvm.kt`, `interfaces_value_classes.kt`, `strings_numbers.kt`,
`sequences_jvm.kt`, and `bug_regressions_jvm.kt` opt into the JVM lane.
`unsigned_progressions.kt` and `collections_wasm.kt` opt into the WASM lane. A
header `// XFAIL: reason` allows only a successful-run stdout mismatch; matching
output reports XPASS and fails the run. Use it only for a tracked difference
and remove it when the case matches `kotlinc`. The same backend markers apply
to single-file runs. Nightly CI uses Kotlin 2.4.20 with JDK 21.

For a standalone JS/Web export (not a WASI program), opt in with a separate
first-eight-line marker pair:

```kotlin
// DIFF_WASM_JS_EXPORT: probe
// DIFF_SKIP_NATIVE
fun probe(): Long = -2L
```

```bash
DIFF_BACKEND=wasm-js bash Scripts/diff_kotlinc.sh Scripts/diff_cases
```

The initial JS lane is restricted to a default-package, zero-argument named
`Long` export with no bundled stdlib, classpath or host imports. It compares
the exported i64 decimal result in Node (without WASI) with stdout of a
stock-only Kotlin wrapper that independently requires the function to return
`Long`. It runs O0 and O2 by default (or select exactly `-O0` or `-O2` with
`DIFF_KSWIFTC_FLAGS`). Compile/runtime failures, missing/wrong-shape exports,
stub diagnostics, mismatched output or runtime stderr fail the case.
`XFAIL`, nonzero-exit markers and other backend markers are not supported by
this initial success-only lane. The ordinary `DIFF_WASM` WASI/Node and
Wasmtime lanes are unchanged. This marker does not claim host capabilities
or source/artifact parity for a full JS stdlib.


`collection_construction.kt` groups Native collection factories, capacity, copy constructors,
and builder/freeze behavior. Keep transformations and ordinary collection usage in
`collections.kt` rather than creating per-regression files.

Every strict JVM parity profile requires exactly one nonempty
`// DIFF_JVM_RUNTIME_PARITY: <mode>` marker in the first eight lines, and
forbids `XFAIL` anywhere in the selected source. Invalid metadata is rejected
before downloading dependencies or building a repository runtime.

Existing `repositoryStdlibRuntimeRegression` and `officialKotlinRuntimeRegression`
fixtures can opt into `// DIFF_JVM_RUNTIME_PARITY: m22-own-class`. The candidate
compiles as module `M22` from `hello.kt`, with the repository runtime JAR as its
only explicit classpath. Stock Kotlin compiles the same source into a consumer
JAR with official Kotlin's compile classpath. Both artifacts execute on the
repository runtime only, using the original package-qualified `HelloKt` entry
point. Preserve each existing adjacent `.out` byte-for-byte as the fixed oracle;
never generate a replacement. Keep `sequence_iterator_consumption_jvm.kt`
standalone to preserve the fixed `sequenceIteratorConsumption` oracle and
the `HelloKt` entry point for both producers. This mode forbids compiler option
and classpath overrides, runtime fallback, and `XFAIL`.

Suites migrated from Swift's `runRuntimeParity` can opt in with
`// DIFF_JVM_RUNTIME_PARITY: class` (or `jar` for former jar-mode tests),
alongside the usual JVM and native-skip markers. Use one default-package
source with one `main`, the default JVM facade, and no extra classpath
dependencies. Both compilers' artifacts run against both official
and self-hosted stdlib, with zero exit status, empty stderr and exact stdout
parity required. Keep fixed case contracts as Kotlin assertions and do not use
`XFAIL` for this mode. Ordinary JVM suites keep their existing runner path.

Use `// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference` only for
former class tests that require the repository runtime and cannot satisfy
four-way parity. Use it once in the first eight lines with the JVM and
native-skip markers and one default-package `main`. The candidate compiles
with the repository JAR as its only explicit classpath (Java 8, module
`JVMTest`, source `hello.kt`) and runs with only that JAR and its own
classes. Stock `kotlinc` compiles and runs with official stdlib and reflect.
Both launches require `-Xverify:all`, zero status, empty stderr and identical
stdout. Keep fixed results as Kotlin assertions. This does not test either
cross-runtime pairing; do not use it to downgrade four-way tests. Extra
compiler or JVM options, classpath overrides and `XFAIL` are not allowed.


For former Swift class tests that compile with no explicit candidate classpath
and launch with **only** the emitted candidate classes, use
`// DIFF_JVM_RUNTIME_PARITY: standalone-class`. The stock Kotlin reference
uses official stdlib and reflect, while the candidate receives neither at
compile time nor at runtime. The fixed original options cannot be overridden;
missing classes, nonzero exits, unexpected stderr and XFAIL are failures.
Use the mode only for the original single-source no-classpath contract, not
for external dependencies or structural classfile tests.

For former official-only class tests that explicitly use only the first
`m11Runtime()` path, use `// DIFF_JVM_RUNTIME_PARITY: official-class-with-stdlib`.
Both producers compile and run with official `kotlin-stdlib.jar` only (not
`kotlin-reflect.jar`), and the stock compiler retains its original no-context-
parameters option set. The existing official-only profiles are unchanged.

For historical class tests that compile the candidate without an explicit
classpath but still launch both producers with official stdlib only, use
`// DIFF_JVM_RUNTIME_PARITY: official-class-stdlib-runtime`. This preserves
the no-reflect callable-reference rendering contract; stock compilation
uses the same stdlib-only classpath without context-parameter flags.


For former `runM10` class-directory tests, use
`// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference`.
KSwiftK emits `JVMTest` class files for Java 8 without an explicit classpath.
Stock `kotlinc` builds an executable JAR with `-include-runtime`; the candidate
runs with only the Kotlin classes extracted from that JAR, never the JAR
itself or its reference user classes. The stock artifact runs via
`java -jar`. The opt-in profile requires both launches to succeed with
identical stdout and no program stderr; external flags and classpaths
aren't permitted. It does not build or load the self-hosted stdlib.

For former M22 class tests that compile without an explicit classpath and
launch the same artifact with both runtimes, use
`// DIFF_JVM_RUNTIME_PARITY: m22-blank-class-dual-runtime`. The candidate
compiles `main.kt` once as `M22` (Java 8). Both launches use `MainKt` and take
only the unmodified classes plus their respective runtime classpath. A
stock `kotlinc` build of the same source provides the stdout reference on the
official runtime. Keep any original fixed expectations as Kotlin checks.
No option or classpath overrides and no `XFAIL` are allowed.

Keep Java deque and stack collection operations together in
`java_deque_stack.kt`; sorting, copy-constructor delegation, checked sorted
navigation and other Java interop remain in `java_interop.kt`.

## JVM optimization parity

The default JVM lane keeps its existing compiler arguments and runs all JVM
profiles. Set `DIFF_BACKEND=jvm DIFF_JVM_OPTIMIZATION=O0` or
`DIFF_BACKEND=jvm DIFF_JVM_OPTIMIZATION=O2` to select a four-way parity run.
Each candidate compilation gets exactly one explicit optimization level. The
stock Kotlin compiler and the repository stdlib producer keep their original
arguments. Nightly reuses the same validated stdlib JAR for the extra O2 run.

| Profile | Explicit optimization |
| --- | --- |
| `class`, `jar` | O0 and O2. Both producers run with the official and repository runtimes under `-Xverify:all`. |
| `official-*`, `standalone-class` | Excluded. These profiles use an official or empty runtime classpath. |
| `own-class-with-official-reference`, `m22-*` | Excluded. These use fixed producer or runtime combinations. |
| Ordinary JVM cases without a parity marker | Excluded. These use the ordinary executable JAR contract. |

An explicit run skips ineligible profiles and fails when nothing qualifies.
Malformed strict markers still fail preflight. Leave `DIFF_KSWIFTC_FLAGS`,
`KOTLINC_CLASSPATH` and Java option environment variables unset. JVM optimization
flags in `DIFF_KSWIFTC_FLAGS` are rejected for all profiles. The runner checks
that the official and repository runtime JARs are distinct.

## Standalone exceptions

Nightly runs [the Native source domains](../diff_source_cases) at O0 and O2
with the stdlib compiled in-module. Each program and its Kotlin reference
must exit successfully and reproduce the adjacent `.out` exactly. The
artifact corpus in this directory runs separately. To run one domain locally,
use `env -u DIFF_STDLIB_LIBRARY DIFF_NATIVE_STDLIB_MODE=source DIFF_KSWIFTC_FLAGS=-O0 bash Scripts/diff_kotlinc.sh Scripts/diff_source_cases/time.kt`.

- [Control flow](../diff_source_cases/control_flow.kt) checks non-local
  returns from Set and IntArray iteration and indexed List iteration.
- [Time](../diff_source_cases/time.kt) checks Duration operations, including
  a DurationUnit ordinal path that differs in the compiled library.
- [Collection views](../diff_source_cases/collection_views.kt) checks inferred
  and erased view types and backing-list mutation. The cached counterpart
  stays in `collection_views.kt`.
- [Classes and delegation](../diff_source_cases/classes_delegation.kt) runs
  inherited captures, AbstractIterator subclasses, generic nullable fields
  interface default bodies, erased generic returns from nested singletons
  and HashSet superclass constructors. Cached coverage remains in
  `classes_delegation.kt` and `nested_object_generic_return_matrix.kt`.
- [Value rendering](../diff_source_cases/interfaces_value_classes.kt) checks
  generated data-class methods for Unit and nullable Unit properties.
- [Native strings](../diff_source_cases/strings_native.kt) tests the
  `CharSequence.length` interface slot with the top-level stdlib extensions
  present in the same module.

The system_output_close.kt case irreversibly closes System.out; a shared
executable would suppress every subsequent case. Keep this one process distinct.

Keep a case standalone only when combining it would change the execution
contract or the selected backends, or when a Swift test requires the original
source as its exact compile input. Document the specific reason, keep the
existing backend markers, and merge the case into its domain once the separate
contract is no longer needed. Do not fold the ten independent compile-reject
inputs into executable suites.

- `property_reference_delegate_operator_scope.kt` keeps the original file-wide
  competing `Any.getValue` / `Any.setValue` extensions isolated. Adding them to
  `classes_delegation.kt` shadows unrelated property-reference delegates and
  changes their return-type resolution, even on stock Kotlin.
- `reified_captured_collection_checks_jvm.kt` and
  `array_constructor_reified_contracts_jvm.kt` retain original source and
  output files (only JVM diff markers added), because Swift ABI/official-runtime
  tests compile these fixtures as exact single or split consumer inputs.
- `default_args_inherited_interface_implementation.kt` remains the exact
  shared source for source-stdlib and separate library/consumer default-owner
  tests. Its public interface, concrete base and leaf declarations must be split
  at main, including the separate invalid consumer which rejects a base-class
  call without the inherited default; Native parity covers cached execution.
- `collections_class_runtime_parity_jvm.kt` and
  `stdlib_jar_runtime_parity_jvm.kt` keep JVM class and JAR emission
  coverage with official and self-hosted runtimes. Inlined grouping
  operations and entry-to-pair output live in `collections_jvm.kt`;
  the strict suites still cover concrete grouping destinations, collection
  runtime overloads, backed views, and boxed and unboxed iterator entry points. The JAR lane
  also covers stdlib calls (including File.resolve, deferred coroutine creation
  and one-shot resume) whose original JAR/runtime pairing must not become
  class emission.
- `typed_annotation_reflection.kt` preserves the `typedannotations` package
  and nested annotation owners used verbatim by the producer metadata/vtable
  assertions. Keep this exact source shared with the separately compiled
  producer/consumer test, including its declarations/main split; the ordinary
  Native lane covers cached standalone execution.
- `coroutines_runtime_parity_jvm.kt` groups normal-entry JVM continuation
  cases that require owned and official class runtimes. It cannot be merged
  into the official-only coroutine domain or suspend-entry launcher without
  changing the producer/runtime or entrypoint contract.
- `class_delegation_generic_methods.kt` is the exact shared program for the
  source-stdlib regression and the separate generic delegate library/consumer
  test. Preserve its independent public Generic, Echo, A and Derived owners
  and split at main for imported binders, forwarders and negative type checks.
  Native differential coverage replaces only its cached standalone execution.
- `result_predicate.kt` runs on both native and Wasm; adding it to a native-only
  domain would lose Wasm coverage, and adding a Wasm marker would opt every
  other case in that domain in.
- `user_collection_class_names.kt` keeps the original `package mypkg` and
  user-declared collection-family names separate. Combining them with
  `collections.kt` shadows the ordinary stdlib collection types, causing
  stock Kotlin type errors and changing the dispatch being tested.
- `suspend_entry_official_runtime_jvm.kt` groups JVM suspend-main cases
  compiled without an explicit candidate classpath and launched with official
  Kotlin jars. Neither a regular main nor the owned or embedded-reference
  runtime profile preserves this launcher contract.
- `reified_member_defaults.kt` remains the exact shared source for the
  source-stdlib test and a separate library producer/consumer test. Its original
  `fixture` package and split at the consumer enum declarations preserve
  reified defaults and reflective vararg type checks across the module boundary;
  the ordinary Native differential lane covers the cached execution.
- `data_objects_package_jvm.kt` uses the original package demo and adjacent
  M22 oracle, because the data-object hash output depends on its fully
  qualified class name. A default-package domain would change the contract.
- `anonymous_object_java_names_jvm.kt` preserves the generated Java binary
  name `HelloKt$main$o$1` and empty simple name. Moving the object into a
  domain helper changes its enclosing method and therefore the observed name;
  retain the isolated class-only `hello.kt` producer and launcher.
- `char_property_dispatch_standalone_class_jvm.kt` keeps the Char property-value
  invocation and implicit receiver tests isolated from the user-declared
  Char.code() and zero-argument Int.invoke() extensions in the language suite.
- `class_annotation_retention.kt` is shared byte-for-byte with the distinct
  Swift producer/consumer metadata test. Keep its `retentioncases` package,
  self-package import alias, and declared annotation names isolated: combining
  it into a default-package domain changes the visibility and retention lookup
  contract and prevents splitting the exact declarations from its main.
- `runtime_exit.kt` checks the actual process exit status, 23, which cannot be
  isolated from other cases in the same executable.
- `coroutines_flow_builder_inference.kt` is the exact shared source for Sema
  builder inference and a distinct producer/consumer library test that splits
  its top-level declarations from its main; retain this standalone source so
  the import aliases and module boundary remain isolated.
- `kt4152_top_level_property_increment.kt` and
  `top_level_property_custom_setter_incdec.kt` preserve the exact top-level
  custom setters and independent process state, including their conflicting
  `box()` entry helpers. The same files remain the Swift source-stdlib inputs;
  the native differential lane covers only the precompiled artifact execution.
- `class_delegation_bound_overloads.kt` is the exact shared compile input for
  the source-stdlib and split producer/consumer delegation tests. Keep this
  source standalone so the producer declarations can be compiled separately
  from its main; the native differential lane covers the artifact execution.
- `array_explicit_set.kt` retains its package and file-scoped competing operator
  overloads for the cached Native lane. Source and fresh-artifact/KIR Swift
  tests consume the same shared code with its leading differential stderr directive;
  do not fold these extensions into unrelated indexed mutation cases.
- `ast_incdec_evaluation_order.kt` is also consumed as a no-stdlib Swift test
  input. `callable_reflection_parameters.kt` is an exact-source Swift execution fixture.
- `nested_object_generic_return_matrix.kt` and
  `kuu2840_exception_thrown_in_finally.kt` remain exact-source Swift inputs for
  the source-stdlib route. Native parity runs their cached-stdlib route without
  duplicating the original program or changing its isolated declarations.
- `nested_initialization.kt` groups nested singleton scope, lazy initialization,
  constructor receiver capture and nested object access. Keep these together;
  other initialization cases remain in `initialization.kt`.
- `annotation_instances.kt` retains `package annotationmethods` because
  annotation rendering includes those fully qualified names.
- `inferred_mutable_callable_references_jvm.kt` and
  `reflection_parameter_names_jvm.kt` preserve the original distinct owned
  JVM class/stock-producer fixtures and their fixed outputs. Both declare
  Counter and have differing mutable-reference vs reflection contracts.
- `produce_inapplicable_scope_extension.kt` and
  `produce_same_arity_wrong_type.kt` each retain their own top-level
  `CoroutineScope.produce` overload and imported fallback candidate set.
  Joining them or another coroutine suite changes the lexical lookup scope,
  which is the behavior under test. The separate source-only nearer user
  overload regression remains in Swift.
- `sequence_aliased_calls.kt` tests import alias resolution; aliasing
  `first` and `firstOrNull` would hide their ordinary implicit imports in a
  shared source file.

- `bound_int_range_class_literal.kt` and `bound_range_class_identity.kt` retain
  the original isolated executables. The minimal file has no explicit classifier
  literal, and the identity matrix performs its initial erased lookup before
  an explicit IntRange class literal. Combining either with other reflection
  cases changes classifier metadata and first-lookup process state.
- `mutable_set_bulk_add_priority.kt` tests file-scoped user overload precedence;
  adding its competing `MutableSet<Int>.addAll` extensions to `collections.kt`
  would change the candidate scope for other ordinary bulk-operation cases.
- `value_classes_runtime_parity_jvm.kt` groups strict owned/official JVM
  value-class carrier and constructor cases with observed generated simple
  names (Box, Text, V, Wide). Keep the official-only declaration route and
  separate observed names rather than silently changing expected output.

- `inherited_generic_default_reference_adapters_jvm.kt` and
  `inherited_only_generic_default_reference_adapters_jvm.kt` keep distinct
  owned JVM class/stock-producer fixtures and their fixed adjacent outputs.
  Both declare Api/IntBase/IntLeaf, with explicit overrides versus inherited
  implementations respectively; do not merge their conflicting declarations.

### Java numeric interop

`java_numeric.kt` groups Native Java primitive wrapper methods, Math static imports/bridges,
and Java seeded random-number interoperability. Keep these together rather than
introducing one file per numeric regression.
