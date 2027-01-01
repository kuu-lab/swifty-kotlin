# Lean parser proofs

Place parser proof modules in this directory. Lake checks every `.lean` file
here and resolves their imports. Modules use the `ParserProofs` prefix, so
`ParserProofs/Example.lean` can be imported as `ParserProofs.Example`.

From the repository root, run:

```bash
cd Sources/LeanParser
lake build                 # verify all proofs and tests (default targets)
lake build ParserProofs      # build proofs without compiling Lean test modules
lake build ParserProofsTests # build Lean tests and their proof/runtime imports
lake build ParserRuntime     # build only C-exported runtime modules and their imports
```

`lakefile.toml` defines three Lake library targets:
- `ParserRuntime`: runtime entry-point modules (`ParserProofs.Runtime.+` and `ParserProofs.MethodDescriptor`) and only the definitions they transitively import. `Scripts/build_lean.sh` builds and links only `ParserRuntime`, so adding or editing proof-only modules does not invalidate the bundled parser library or Swift builds.
- `ParserProofs` (default target): proof, runtime, and contract modules under `ParserProofs/`.
- `ParserProofsTests` (default target): test modules under `TestSources/ParserProofs/Tests/`. Their import names still start with `ParserProofs.Tests`.

Use the Lean version pinned in `lean-toolchain`. Elan selects it automatically
when running Lake from this directory. The build treats warnings as errors,
including proofs that use `sorry`.

Pull requests and the merge queue run the proof build as part of the CI gate.
Nightly verification runs the same proof build.

## Reproduce the parser checks from CI

Run this command from the repository root to generate the type-argument
and function-parameter 791-case oracles and exercise the Swift parser with the
bundled Lean library. Block dispatch also uses the type-argument corpus to
compare the CST, diagnostics, and cursor with the previous Swift block loop:

```bash
bash Scripts/check_lean.sh
```

The script builds the bundled library, checks the proofs, and sets both
oracle paths for the Swift parity suites.

## Add a feature without editing shared files

Put the Lean code in the domain file whose name starts with that feature's first CamelCase word. Keep the file at or under about 1000 lines. If the edit would pass that, add another file in the same domain. Leave `Bridge.c` and `LeanParser.swift` unchanged so concurrent pull requests do not edit the same lines. The Maven version comparison is the reference example.

Keep proofs, runtime exports, and Lean tests in separate directories. Do not put a proof that `ParserRuntime` does not import into a module that it does import. Combine two sources only when they import the same modules and neither namespace contains the other. A declaration in the parent namespace would otherwise become the `run` the other source already called.

| Layer | File | Notes |
| --- | --- | --- |
| Proof | `ParserProofs/<Domain>.lean` | Definitions and theorems for that domain. |
| Lean export | `ParserProofs/Runtime/<Domain>.lean` | `@[export]` entry points and `@[extern]` callbacks. Use an alphanumeric file name. When the file has several `namespace ParserProofs.Runtime.<Name>` blocks, write `-- @describe <abi> ParserProofs.Runtime.<Name>.run` on each operation. |
| C bridge | `Bridge/<Feature>.c` | Include `../BridgeSupport.h`. Do not declare `kswiftk_lean_*` prototypes: `Scripts/build_lean.sh` generates them from the Lean IR into `GeneratedLeanFFI.h`, which `BridgeSupport.h` includes. Call `kswiftk_lean_bridge_prepare_thread()` before Lean code, and use `kswiftk_lean_bridge_unpack_uint64` or `kswiftk_lean_bridge_run_batch` for results. |
| Swift | `Sources/CompilerCore/Parser/LeanFeatures/LeanParser+<Feature>.swift` | Declare the `@convention(c)` type and resolve it once with `LeanParser.featureSymbol(_:as:)`. |
| Test | A Swift test suite for the feature | Register it in `Scripts/check_lean.sh` when CI must run it with the Lean runner. |

`Scripts/build_lean.sh` generates `kswiftk_lean_bridge_initialize_runtime_modules`
from every module in `ParserProofs/Runtime/` and compiles every file in
`Bridge/`. The parser calls the generated initializer once. Lean initializes
dependencies through their importing modules, so new features need no
per-module initialization in `Bridge.c`.

Feature files can use the shared token helpers directly. In Swift, `ReadToken`,
`TokenCode`, `tokenCode(_:)`, `LookaheadOperation`, the other `@convention(c)`
type aliases, and `bindings` are internal for this reason. To use an existing
binding such as `lookahead` with a new operation, keep the operation code in the
feature file instead of adding a case to `LookaheadOperation`. In C,
`BridgeSupport.h` declares the callback types, `parser_callbacks`, and
`kswiftk_lean_bridge_run_word_plan`. Put a feature's extra callbacks in its own
struct and point `parser_callbacks.feature` at it instead of adding fields to
`parser_callbacks`.

`featureSymbol` returns `nil` when the bundle or the symbol is missing, so an
unavailable feature does not disable the rest of the bundle. Callers must surface
a missing result when they need that feature. Keep Swift reference implementations
used for parity checks in the test target. Existing features
stay in `Bridge.c` and `LeanParser.swift` until someone touches them.

## Generated record bindings

Boxing decisions use the shared word-buffer entry point. JVM constant-pool placement uses a generated scalar entry point. Both use the record types of the Lean operation as their schema.

Declare the operation under `ParserProofs.Runtime` and annotate its entry point in that `.lean` file with `-- @describe word` or `-- @describe scalar` (which registers `ParserProofs.Runtime.<Module>.run`; an explicit `-- @describe <abi> <function>` pair is also accepted). `Scripts/build_lean.sh` discovers `-- @describe` directives from `Sources/LeanParser/ParserProofs/Runtime/*.lean` and synthesizes the `#describe` driver at build time so concurrent PRs do not conflict on a central manifest. The word ABI accepts records of unsigned words, word-sized natural numbers and booleans. The scalar ABI accepts fixed-width unsigned integer fields and packs the result into a single integer with a spare value for runtime failure. Both symbol lookup and dispatch distinguish schema revisions. The separately described `borrowedTokenScan` ABI is restricted to synchronous token scans with an explicit context/count, optional start/limit and audited machine-width flags, and `IO UInt64` or the single pure `UInt64` result. Only known shipped callback symbols and their exact shapes are accepted: the generator emits the existing C transport and typed Swift lookup without converting the borrowed token slice into a word array. The C callback is valid only during the call; Lean IO failure still returns `UINT64_MAX`; initialization failure retains the old per-symbol `0` or `UINT64_MAX` convention.

Run `bash Scripts/build_lean.sh` to regenerate the Swift, C and Lean bindings from the elaborated types; they are build artifacts and are not committed. `bash Scripts/build_lean.sh --generate-bindings` regenerates them without relinking the parser library. To compare the migrated operations with a built pre-migration checkout, run `bash Scripts/experiments/typed_lean/run.sh /path/to/baseline`.

## Batch ABI for Sema, KIR, and code generation

Use `LeanBatchCall` in Swift and `ParserProofs.Runtime.LeanBatch` in Lean.
Resolve each operation's `kswiftk_lean_batch_<operation>` symbol from the same
initialized bundle as the parser. In `Bridge.c`, implement the entry point by
passing its Lean `IO Unit` computation to `run_lean_batch`.

```c
int32_t kswiftk_lean_batch_operation(uint32_t version,
                                    const uint64_t *input, size_t input_count,
                                    uint64_t *output, size_t output_capacity,
                                    size_t *written_count);
```

The ABI version is `1`. Counts and capacities are in 64-bit words. The caller
owns the disjoint buffers for the duration of the synchronous call and supplies
a writable `written_count`. A zero-length input or output may use a null
pointer. Lean reads input by zero-based index and appends output in order. A
read beyond the input or an append beyond capacity fails before accessing that
cell. On success, `written_count` is the number of words produced, including
zero for an empty result. On failure, it is zero when supplied, and the caller
discards any partial output.

| Status | Meaning |
| --- | --- |
| `0` | Success |
| `1` | Unsupported ABI version |
| `2` | Invalid buffer arguments |
| `3` | Input read out of bounds |
| `4` | Output capacity exceeded |
| `5` | Lean computation returned an I/O error |
| `6` | Lean thread initialization failed |

Each operation defines its payload and validates any indices encoded in its
input before using them. A valid negative answer is part of a successful
payload. For example, override default provider resolution returns one word
per root, with `UINT64_MAX` for a root with no provider. Its input is the node
count, the root count, the root indices, then each node's flags, candidate
count, and candidate indices. Flag bits 0 and 1 indicate an explicit default
and an override, respectively.
