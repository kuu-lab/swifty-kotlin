# kotlinx.atomicfu 0.33.0 API reference note

Reference note for `kotlinx.atomicfu` **0.33.0** (upstream commit [`fc175fc575419ca9eae0d3c14cefe9c5cd7ca351`](https://github.com/Kotlin/kotlinx-atomicfu/commit/fc175fc575419ca9eae0d3c14cefe9c5cd7ca351), Kotlin 2.3.10, tracked in KUU-1732).

## Scope summary
- **Common/Native ABI surface**: 150 ABI identities (126 unique rendered signatures; 142 `public` + 8 `@PublishedApi internal`).
- **Explicit JS/Wasm exclusions**: 5 JS/Wasm-only identities (`Lock` getter, `ReentrantLock` constructor/`lock`/`tryLock`/`unlock`). On Native, `ReentrantLock` is a `typealias` to `SynchronizedObject`.
- **Non-existent / unsupported names in 0.33.0**: `compareAndExchange`, `load`, `store`, `MemoryOrder` are not part of this pinned surface.
- **Native-only overrides**: scalar `toString` overrides live in Native `AtomicFU.kt`; `TraceBase` members come from `Trace.common.kt` while `Trace` factory/format declarations are Native `actual`s.

Actual compiler/runtime registration and operations are tracked separately; upstream snapshots and source files can be fetched directly from the pinned commit above when implementing.
