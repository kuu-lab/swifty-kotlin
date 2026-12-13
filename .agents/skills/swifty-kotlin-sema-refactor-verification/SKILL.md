---
name: Swifty-Kotlin Sema Refactor Verification
description: Choosing a proportionate verification gate for a test-only Sema consolidation PR in swifty-kotlin — which suites actually cover the change, and why the full diff_kotlinc directory belongs in CI rather than an interactive session.
---

# Swifty-Kotlin Sema Refactor Verification

## Devin Secrets Needed
None.

## When to use

The PR touches only `Tests/CompilerCoreTests/Sema/*.swift`, or adds a small source fix for
Sema lookup, and the question is "did the refactor preserve behaviour" rather than "does
this new feature work". The goal is a gate that is proportionate: the front end has a
suite that covers all of Sema, and reaching for the whole-repo diff gate instead costs
tens of minutes without covering anything more.

Command syntax, environment variables, and golden-update flags are in
[`AGENTS.md`](../../../AGENTS.md).

## Standard gate

```bash
bash Scripts/swift_test.sh --filter SmokeTests   -Xswiftc -swift-version -Xswiftc 6
bash Scripts/swift_test.sh --filter CompilerCoreTests -Xswiftc -swift-version -Xswiftc 6
bash Scripts/validate_runtime_abi_links.sh -Xswiftc -swift-version -Xswiftc 6
```

- `CompilerCoreTests` covers every Sema and front-end suite, `AnnotationSemanticTests`
  included. A narrower regex over the specific suites you touched is fine for iteration,
  but the target-wide run is what proves a consolidation didn't drop a case.
- `validate_runtime_abi_links.sh` is a thin wrapper that `exec`s `swift_test.sh` with
  `--filter RuntimeABIExternalLinkValidationTests` and forwards `"$@"`, which is why the
  language-mode flags work on it.
- `-Xswiftc -swift-version -Xswiftc 6` is what [`AGENTS.md`](../../../AGENTS.md)
  recommends for matching CI. `Package.swift` already sets `swiftLanguageModes: [.v6]`, so
  it is belt-and-braces rather than load-bearing; the flags CI adds that a local run does
  not are `-Xswiftc -strict-concurrency=complete -Xswiftc -warn-concurrency`
  (`.github/workflows/ci.yml`).
- Add `swift package clean` before building **only** if a source change appears to have no
  effect — SwiftPM skips re-linking when a checkout leaves source mtimes older than the
  binary. It is a several-minute cost, not a default step.

## Scoping `diff_kotlinc.sh`

The corpus contains 19 runnable domain suites and 10 compile-reject inputs. It checks
program output and exit status against kotlinc; compile-reject files compare acceptance
only. Native runs every suite except files marked `// DIFF_SKIP_NATIVE`. JVM and WASM
run suites marked `// DIFF_JVM` and `// DIFF_WASM`.

A test-only Sema consolidation usually needs no diff run: it cannot change emitted
behavior. When a Sema change affects overload selection, run the relevant execution
suite, such as `calls_generics.kt` or `closures_smartcasts.kt`:

```bash
bash Scripts/diff_kotlinc.sh Scripts/diff_cases/calls_generics.kt
```

Run `bash Scripts/diff_kotlinc.sh Scripts/diff_cases` when changes span several runtime
behaviors or when CI needs local reproduction. Nightly CI runs native O0/O2 and the
marked JVM/WASM suites.
