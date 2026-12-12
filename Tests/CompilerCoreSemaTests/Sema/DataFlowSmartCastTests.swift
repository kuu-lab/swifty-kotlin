#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// MARK: - Outer stable-property smart cast inside a local class member
//
// Targets: Sema/TypeCheck/ExprTypeChecker+LocalNominalInference.swift
//          Sema/DataFlow/Analysis+StableReferences.swift `resolveStableReference`
//
// KUU-4605: a function-local class captures the enclosing function's receiver
// *value*. The enclosing class's outer-receiver tower entry carries the class
// symbol, but smart-cast flow references are keyed by the receiver value symbol
// (`receiverParameterSymbol(for:)`), so `resolveStableReference` returned nil
// and the non-null smart cast on the captured `this` was dropped inside the
// local class's member bodies. kotlinc keeps the cast. Explicit-return members
// were masked by the speculative member double-check (DEBT-SEMA-001); inferred
// returns (`fun read() = stable`) genuinely inferred `String?` and failed.

extension DataFlowAndSemaRegressionTests {

    private static let localClassOuterSmartCastSources: [String] = [
        // sample0 — explicit return type: the smart cast must narrow `stable`
        // to String inside the local class member.
        """
        package lcs0
        class Outer {
            val stable: String? = "ok"
            fun f() {
                if (stable != null) {
                    class Local {
                        fun read(): String = stable
                    }
                    val s: String = Local().read()
                }
            }
        }
        """,
        // sample1 — inferred return type: `read()` must infer String, not
        // String?, so the typed assignment only passes when the cast survives.
        """
        package lcs1
        class Outer {
            val stable: String? = "ok"
            fun f() {
                if (stable != null) {
                    class Local {
                        fun read() = stable
                    }
                    val s: String = Local().read()
                }
            }
        }
        """,
        // sample2 — block-body member and a captured local val.
        """
        package lcs2
        fun f() {
            val captured: String? = "local"
            if (captured != null) {
                class Local {
                    fun read(): String {
                        return captured
                    }
                }
                val s: String = Local().read()
            }
        }
        """,
        // sample3 — negative control: a mutable outer property must NOT be
        // smart-cast (kotlinc rejects it too), so `read()` stays String? and
        // the typed assignment must report SEMA-0468.
        """
        package lcs3
        class Outer {
            var mutable: String? = "ok"
            fun f() {
                if (mutable != null) {
                    class Local {
                        fun read() = mutable
                    }
                    val s: String = Local().read()
                }
            }
        }
        """,
        // sample4 — the local class sits inside a receiver lambda (`with`)
        // within a plain member function. The lambda has its own `this`
        // (String), but `enclosingFunctionSymbol` stays `f`, whose receiver is
        // the `Outer` instance, so the smart cast must survive (kotlinc accepts).
        """
        package lcs4
        class Outer {
            val stable: String? = "ok"
            fun f() {
                if (stable != null) {
                    with("lambda") {
                        class Local {
                            fun read(): String = stable
                        }
                        val s: String = Local().read()
                    }
                }
            }
        }
        """,
        // sample5 — member *extension*: the extension receiver (`this`, a
        // String) differs from the `Outer` dispatch receiver that owns
        // `stable`. kotlinc accepts the cast, but kswiftc conservatively keeps
        // rejecting it rather than risk binding the outer entry to the wrong
        // instance. Uses an inferred return so the loss is not masked by the
        // class-member double-check; pins the safe-rejection behaviour.
        """
        package lcs5
        class Outer {
            val stable: String? = "ok"
            fun String.ext() {
                if (stable != null) {
                    class Local {
                        fun read() = stable
                    }
                    val s: String = Local().read()
                }
            }
        }
        """,
        """
        package lcs6
        class Outer {
            val stable: String? = "ok"
            fun f() {
                if (stable != null) {
                    with("lambda") {
                        fun local() {
                            class Local {
                                fun read() = stable
                            }
                            val s: String = Local().read()
                        }
                        local()
                    }
                }
            }
        }
        """,
    ]

    private static nonisolated(unsafe) var _localClassOuterSmartCastCtx: (CompilationContext, [String])?

    private func localClassOuterSmartCastCtx() throws -> (CompilationContext, [String]) {
        if let cached = Self._localClassOuterSmartCastCtx { return cached }
        var result: (CompilationContext, [String])?
        try withTemporaryFiles(contents: Self.localClassOuterSmartCastSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let ctx = try #require(result)
        Self._localClassOuterSmartCastCtx = ctx
        return ctx
    }

    @Test
    func localClassMemberKeepsOuterStableSmartCast() throws {
        let (ctx, paths) = try localClassOuterSmartCastCtx()
        for index in [0, 1, 2, 4, 6] {
            let diagnostics = diagnosticsForPath(paths[index], in: ctx)
            #expect(diagnostics.isEmpty, "sample\(index) unexpected diagnostics: \(diagnostics.map(\.code))")
        }
        for index in [3, 5] {
            let diagnostics = diagnosticsForPath(paths[index], in: ctx)
            #expect(
                diagnostics.contains { $0.code == "KSWIFTK-SEMA-0468" },
                "sample\(index) must report SEMA-0468: \(diagnostics.map(\.code))"
            )
        }
    }
}

// MARK: - Smart-cast persistence across later flow splits in a branch
//
// Targets: Sema/DataFlow/Analysis.swift `DataFlowState.includingMembers`
//          TypeCheck/CallTypeChecker+TypeConstructionHelpers.swift `applyContractEffects`
//
// KUU-3928: `ctx.flowState` is a snapshot taken at the entry of a `then`/`else`
// branch (or loop body). A narrowing applied inside the branch — `require`/`check`
// contracts, an `is` check — writes only into `locals`. A later flow split in the
// same branch (another contract call, a nested `if`/`when`) rebuilt its base from
// the stale branch-entry entry via `includingMembers`, and applying the split
// result back to `locals` overwrote the refined type, so a valid
// `source.position = position` on the smart-cast receiver reported SEMA-0022
// (okio FileHandle.kt).

extension DataFlowAndSemaRegressionTests {

    private static let smartCastPersistenceSources: [String] = [
        // sample0 — the ticket's minimal repro: `require` narrows `source`,
        // then `check` splits flow again and must keep the refinement.
        """
        package sample0
        interface Source
        class RealBufferedSource(val source: Source, val buffer: Long) : Source

        abstract class FileHandle {
            fun position(source: Source): Long = 0
            private class FileHandleSource(
                val fileHandle: FileHandle,
                var position: Long,
                var closed: Boolean = false
            ) : Source
            fun reposition(source: Source, position: Long) {
                if (source is RealBufferedSource) {
                    val fileHandleSource = source.source
                    require(fileHandleSource is FileHandleSource && fileHandleSource.fileHandle === this) { "bad" }
                    fileHandleSource.position = position
                } else {
                    require(source is FileHandleSource && source.fileHandle === this) { "bad" }
                    check(!source.closed) { "closed" }
                    source.position = position
                }
            }
        }
        """,
        // sample1 — a plain `if` split after the contract narrowing must not
        // reset the refined type either (same stale-base path).
        """
        package sample1
        interface Source
        class RealBufferedSource(val source: Source) : Source

        abstract class FileHandle {
            private class FileHandleSource(
                val fileHandle: FileHandle,
                var position: Long,
                var closed: Boolean = false
            ) : Source
            fun reposition(source: Source, position: Long) {
                if (source is RealBufferedSource) {
                } else {
                    require(source is FileHandleSource) { "bad" }
                    if (source.closed) {
                        source.position = position
                    }
                    source.position = position
                }
            }
        }
        """,
        // sample2 — `returns() implies` contracts (`requireNotNull`) take the
        // `.normally` implication path, which must likewise start from the
        // locals-inclusive state.
        """
        package sample2
        interface Source
        class RealBufferedSource(val source: Source) : Source

        abstract class FileHandle {
            private class FileHandleSource(
                val fileHandle: FileHandle,
                var position: Long
            ) : Source
            fun reposition(source: Source, position: Long, token: Any?) {
                if (source is RealBufferedSource) {
                } else {
                    require(source is FileHandleSource) { "bad" }
                    requireNotNull(token)
                    source.position = position
                }
            }
        }
        """,
        // sample3 — the `then` branch carries the same snapshot: narrowing
        // inside it must survive a later split too.
        """
        package sample3
        interface Source
        class RealBufferedSource(val source: Source) : Source

        abstract class FileHandle {
            private class FileHandleSource(
                val fileHandle: FileHandle,
                var position: Long
            ) : Source
            fun reposition(source: Source, position: Long) {
                if (source is RealBufferedSource) {
                    val inner = source.source
                    require(inner is FileHandleSource) { "bad" }
                    check(true) { "x" }
                    inner.position = position
                } else {
                }
            }
        }
        """,
        // sample4 — negative control: a real reassignment still legitimately
        // drops the smart cast, so `s.position` on the widened `s` stays
        // unresolved (SEMA-0022 is expected here).
        """
        package sample4
        interface Source
        class RealBufferedSource(val source: Source) : Source

        abstract class FileHandle {
            private class FileHandleSource(
                val fileHandle: FileHandle,
                var position: Long
            ) : Source
            fun reposition(source: Source, position: Long, other: Source) {
                var s = source
                if (s is RealBufferedSource) {
                } else {
                    require(s is FileHandleSource) { "bad" }
                    check(true) { "x" }
                    s = other
                    s.position = position
                }
            }
        }
        """,
    ]

    private static nonisolated(unsafe) var _smartCastPersistenceCtx: (CompilationContext, [String])?

    private func smartCastPersistenceCtx() throws -> (CompilationContext, [String]) {
        if let cached = Self._smartCastPersistenceCtx { return cached }
        var result: (CompilationContext, [String])?
        try withTemporaryFiles(contents: Self.smartCastPersistenceSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let ctx = try #require(result)
        Self._smartCastPersistenceCtx = ctx
        return ctx
    }

    @Test
    func contractCallInElseBranchKeepsEarlierSmartCast() throws {
        let (ctx, paths) = try smartCastPersistenceCtx()
        for path in paths.dropLast() {
            let diagnostics = diagnosticsForPath(path, in: ctx)
            #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics.map(\.code))")
        }
        // sample4 is the negative control: the write legitimately invalidated
        // the cast, so the unresolved-member diagnostic must still fire.
        let reassignedDiagnostics = diagnosticsForPath(paths[4], in: ctx)
        #expect(
            reassignedDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" },
            "Reassignment must keep reporting SEMA-0022: \(reassignedDiagnostics.map(\.code))"
        )
    }
}

// MARK: - Object member call trailing-lambda inference

// Targets: TypeCheck/CallTypeChecker+MemberCallInferenceContext.swift

extension DataFlowAndSemaRegressionTests {

    // MARK: - Shared Sema context

    private static let sharedSources: [String] = [
        """
        package sample0
        data class Foo(val x: Int)

        object Registry {
            fun update(block: (Foo) -> Foo): Foo = block(Foo(0))
        }

        fun main() {
            println(Registry.update { m -> m.copy(x = m.x + 1) }.x)
        }
        """,
        """
        package sample1
        object Registry {
            fun update(block: (Int) -> Int): Int = block(5)
        }

        fun main() {
            println(Registry.update { it + 1 })
        }
        """,
        """
        package sample2
        data class Foo(val x: Int)

        class Registry {
            fun update(block: (Foo) -> Foo): Foo = block(Foo(0))
        }

        fun main() {
            println(Registry().update { m -> m.copy(x = m.x + 1) }.x)
        }
        """
    ]

    private static nonisolated(unsafe) var _sharedCtx: (CompilationContext, [String])?

    private func sharedCtx() throws -> (CompilationContext, [String]) {
        if let cached = Self._sharedCtx { return cached }
        var result: (CompilationContext, [String])?
        try withTemporaryFiles(contents: Self.sharedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        let ctx = try #require(result)
        Self._sharedCtx = ctx
        return ctx
    }
    // DEBT-DIFF-006: a named `object`'s member function taking a lambda
    // parameter (e.g. `(Foo) -> Foo`) failed to infer the lambda's parameter
    // type when called via a trailing lambda literal. Root cause:
    // tryInferFQNPackageTopLevelCall misidentified `SomeObject.member(...)`
    // as a package-qualified top-level call (like `kotlin.math.abs(x)`)
    // whenever a symbol happened to be registered under the same
    // owner-FQName + member-name path, and that fallback infers every
    // argument eagerly with no expected type — leaving the lambda's `it`/
    // named parameters unresolved.
    //
    // All three shared sources are checked by this one test:
    // - sample0: the data-class-copy case above.
    // - sample1: the same bug reached with an implicit single-parameter lambda
    //   (`it`) and a primitive receiver type, which fails earlier (at `it`
    //   itself) than the data-class-copy case.
    // - sample2: control — a class instance (as opposed to an object
    //   singleton) already worked before the fix; kept as a same-shape
    //   control so a future change can't silently regress this case while
    //   "fixing" the object case.
    @Test func testObjectMemberFunctionInfersTrailingLambdaParameterType() throws {
        let (ctx, paths) = try sharedCtx()
        let diagnostics = paths.flatMap { diagnosticsForPath($0, in: ctx) }
        #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics.map(\.code))")
    }
}
#endif
