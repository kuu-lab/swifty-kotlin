@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ClosureMutationSmartCastTests {
    @Test(arguments: [false, true], [0, 64])
    func deferredWriteProofUsesAllLocalIDsAcrossUnrelatedAndNewLocals(unsafe: Bool, filler: Int) throws {
        let extra = (0..<filler).map { "class Plain\($0) { fun value(): Int = 0 }" }.joined(separator: "\n")
        let second = unsafe
            ? """
                var other: Buf? = null
                other = Buf()
                val update = { val snapshot = other; second = snapshot }
                other = null
              """
            : "val update = { second = Buf() }"
        let ctx = makeNullableCaptureContext("""
            class Buf { fun write(c: Long) {} }
            \(extra)
            fun f() {
                var first: Buf? = null
                val firstFill = { first = Buf() }
                firstFill()
                if (first != null) first.write(1L)
                val newlyIntroduced = 1
                var second: Buf? = Buf()
                \(second)
                update()
                if (second != null) { update(); second.write(2L) }
            }
            """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        if unsafe {
            #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0002"], "\(errors)")
        } else {
            #expect(errors.isEmpty, "\(errors)")
        }
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.symbols(ofKind: .local)
            == sema.symbols.allSymbols().filter { $0.kind == .local }.map(\.id))
    }

    @Test func narrowsBufferInSuspendFinallyBeforeAppend() throws {
        let ctx = try semaContext(from: """
        class Buf { fun readString(): String = "" }
        suspend fun f(out: Appendable) {
            var outBuffer: Buf? = null
            fun bufferBytes(count: Long) {
                if (outBuffer == null) { outBuffer = Buf() }
            }
            try { bufferBytes(1) } finally {
                if (outBuffer != null) out.append(outBuffer.readString())
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun fill() { if (buf == null) buf = Buf() }; fill(); if (buf != null) buf.readString()",
        "fun fill() { buf = Buf() }; try { fill() } finally { if (buf != null) buf.readString() }",
        "val fill = { buf = Buf() }; fill(); if (buf != null) buf.readString()",
        "fun fill() { buf = Buf() }; if (buf != null) { fill(); buf.readString() }",
        "fun fill() { buf = Buf() }; fill(); if (buf is Buf) buf.readString()"
    ])
    func narrowsOuterNullableWithNonNullClosureWrites(body: String) throws {
        let ctx = makeNullableCaptureContext("""
        class Buf { fun readString(): String = "ok" }
        suspend fun f() {
            var buf: Buf? = null
            \(body)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (buf == null) { buf = Buf() }; buf.write(count)",
        "if (buf == null) buf = Buf(); buf.write(count)",
        "buf = Buf(); buf.write(count)",
        "if (buf != null) buf.write(count)",
        "if (buf == null) { buf = Buf() } else { buf.write(count) }; buf.write(count)",
        "buf = Buf(); when (count) { 1L -> { buf.write(count); buf = null }; else -> buf.write(count) }",
        "buf = Buf(); try { buf.write(count) } finally { buf = null }"
    ])
    func narrowsCapturedNullableWithinMutatingLocalFunction(body: String) throws {
        let ctx = makeNullableCaptureContext("""
        class Buf { fun write(c: Long) {} }
        fun f(src: Int) {
            var buf: Buf? = null
            fun g(count: Long) {
                if (count > 0L) { \(body) }
            }
            g(1L)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun g() { if (buf == null) buf = Buf() }; buf.write(1L)",
        "fun g() { buf = Buf(); buf = null; buf.write(1L) }",
        "fun g(flag: Boolean) { if (flag) buf = Buf(); buf.write(1L) }",
        "fun clear() { buf = null }; fun g() { if (buf == null) buf = Buf(); buf.write(1L) }",
        "fun g() { val clear = { buf = null }; if (buf == null) buf = Buf(); buf.write(1L) }",
        "if (buf != null) { fun g() { buf = null; buf.write(1L) } }",
        "fun g(flag: Boolean) { if (buf != null) { buf = null; if (flag) {}; buf.write(1L) } }",
        "fun g(flag: Boolean) { buf = Buf(); while (flag) { buf = null }; buf.write(1L) }",
        "fun g() { buf = Buf(); for (n in 0..1) { buf = null }; buf.write(1L) }",
        "fun g(flag: Boolean) { buf = Buf(); do { buf = null } while (flag); buf.write(1L) }",
        "fun g(flag: Boolean) { buf = Buf(); when { flag -> buf = null }; buf.write(1L) }",
        "fun g() { buf = Buf(); try { buf = null } finally {}; buf.write(1L) }",
        "fun clear() { buf = null }; if (buf != null) { clear(); buf.write(1L) }",
        "val clear = { buf = null }; if (buf != null) buf.write(1L)",
        "fun maybe(): Buf? = null; fun fill() { buf = maybe() }; if (buf != null) buf.write(1L)",
        "var other: Buf? = null; other = Buf(); val fill = { buf = other }; other = null; if (buf != null) { fill(); buf.write(1L) }",
        "var other: Buf? = null; other = Buf(); val fill = { val snapshot = other; buf = snapshot }; other = null; if (buf != null) { fill(); buf.write(1L) }"
    ])
    func rejectsUnsafeCapturedNullableNarrowing(body: String) throws {
        let ctx = makeNullableCaptureContext("""
        class Buf { fun write(c: Long) {} }
        fun f() {
            var buf: Buf? = null
            \(body)
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0022" || $0.code == "KSWIFTK-SEMA-0026"
        }, "Expected a nullable receiver diagnostic, got: \(ctx.diagnostics.diagnostics.map(\.code))")
    }

    @Test func rejectsNullableCompoundClosureWrite() throws {
        let ctx = makeNullableCaptureContext("""
        operator fun Any?.plus(i: Int): Any? = null
        fun f() {
            var x: Any? = "hi"
            fun clear() { x += 1 }
            if (x != null) { clear(); val y: Any = x }
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Expected the nullable compound write to prevent narrowing")
    }

    private func makeNullableCaptureContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [
        "val cap = { s = 5 }; if (s is String) println(s.length); println(cap)",
        "val cap = { s = 5 }; when (s) { is String -> println(s.length) }; println(cap)",
        "if (s is String) { val cap = { s = 5 }; println(s.length); println(cap) }",
        "fun change() { s = 5 }; if (s is String) println(s.length)",
        "val cap = { val nested = { s = 5 }; println(nested) }; if (s is String) println(s.length)",
        "run { val cap = { s = 5 }; println(cap) }; if (s is String) println(s.length)",
        "val cap = { run { s = 5 } }; if (s is String) println(s.length); println(cap)"
    ])
    func rejectsTypeNarrowing(body: String) throws {
        let ctx = try semaContext(from: """
        fun main() {
            var s: Any = "hi"
            \(body)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test(arguments: [
        "val cap = { println(s) }; if (s is String) println(s.length); println(cap)",
        "s = 5; if (s is String) println(s.length)",
        "run { s = 5 }; if (s is String) println(s.length)",
        "run { s = 5; if (s is String) println(s.length) }",
        "run { run { s = 5 } }; if (s is String) println(s.length)",
        "val cap = { var s: Any = 5; s = 6 }; if (s is String) println(s.length); println(cap)",
        "val cap = { var t: Any = s; t = 5 }; if (s is String) println(s.length); println(cap)",
        "val cap = { var t: Any = 5; t = \"hi\"; if (t is String) println(t.length) }; println(cap)"
    ])
    func preservesStableAndDirectlyAssignedLocals(body: String) throws {
        let ctx = try semaContext(from: """
        fun main() {
            var s: Any = "hi"
            \(body)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["", "inline fun inPlace(block: () -> Unit) { block() }"])
    func distinguishesInlineAndEscapingParameters(definition: String) throws {
        let inlineCall = !definition.isEmpty
        let ctx = try semaContext(
            from: """
            \(inlineCall ? definition : "fun retain(block: () -> Unit): () -> Unit = block")
            fun main() {
                var s: Any = "hi"
                \(inlineCall ? "inPlace" : "retain") { s = 5 }
                if (s is String) println(s.length)
            }
            """,
            expecting: inlineCall ? [] : [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)],
            includeStdlib: true
        )
        if inlineCall {
            #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        } else {
            assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        }
    }

    @Test func rejectsNullableNarrowing() throws {
        let ctx = try semaContext(from: """
        fun main() {
            var s: String? = "hi"
            val cap = { s = null }
            if (s != null) println(s.length)
            println(cap)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }
}

@Suite
struct UninitializedLocalValSmartCastTests {
    private func makeContext(_ source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        _ = try #require(CompilerOptions.defaultStdlibLibraryPath, "Expected a prepared shared stdlib artifact")
        return makeContextFromSource(source, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func firstAssignmentNarrowsDeclaredValToString() throws {
        let ctx = try makeContext("""
        fun box(): String {
            val value: Any?
            value = "OK"
            return if (value.length == 2) "OK" else "FAIL"
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func firstAssignmentNarrowsDeclaredValToBoolean() throws {
        let ctx = try makeContext("""
        fun box(): String {
            val value: Any?
            value = true
            return if (value.compareTo(false) == 1) "OK" else "FAIL"
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (flag) value = \"one\" else value = \"two\"",
        "when (flag) { true -> value = \"one\"; false -> value = \"two\" }",
        "try { value = \"one\" } catch (error: Exception) { value = \"two\" }"
    ])
    func sameSubtypeAssignedOnEveryCompletingBranchIsJoined(_ assignment: String) throws {
        let ctx = try makeContext("""
        fun read(flag: Boolean): Int {
            val value: Any?
            \(assignment)
            return value.length
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func differentBranchTypesJoinWithoutNarrowingToEitherType() throws {
        let ctx = try makeContext("""
        fun read(flag: Boolean): Int {
            val value: Any?
            if (flag) value = "one" else value = true
            return value.length
        }
        """)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test func initializedDeclaredValKeepsItsDeclaredType() throws {
        let ctx = try makeContext("""
        fun read(): Int {
            val value: Any? = "OK"
            return value.length
        }
        """)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test(arguments: [
        "var value: Any? = \"OK\"; value = true; value.length",
        "var value: Any? = \"OK\"; val overwrite = { value = true }; value.length"
    ])
    func mutableLocalsAreNotNarrowedAcrossWrites(_ body: String) throws {
        let ctx = try makeContext("""
        fun read() {
            \(body)
        }
        """)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test func uninitializedReadIsStillRejected() throws {
        let ctx = try makeContext("""
        fun read() {
            val value: Any?
            value.toString()
        }
        """)
        try runSema(ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0031", in: ctx)
    }
}

/// KUU-2398: member calls in a nested companion builder receiver lambda must
/// resolve against the lambda's `Builder` receiver.
@Suite
struct NestedCompanionBuilderReceiverLambdaTests {

    @Test
    func nestedCompanionBuilderResolvesAddInDirectAndElseBranchLambdas() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        class JSONObject {
            class Builder { fun add(key: String, value: Int?) {} }
            companion object {
                fun build(size: Int, block: Builder.() -> Unit): JSONObject = JSONObject()
            }
        }

        fun use(): JSONObject = JSONObject.build(size = 1) { add("key", null) }

        fun useElse(flag: Boolean): JSONObject = if (flag) JSONObject() else
            JSONObject.build(size = 1) { add("key", null) }

        fun useSameLine(flag: Boolean): JSONObject =
            if (flag) JSONObject() else JSONObject.build(size = 1) { add("key", null) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        let sema = try #require(ctx.sema)
        let jsonObjectName = ctx.interner.intern("JSONObject")
        let builderName = ctx.interner.intern("Builder")
        let addName = ctx.interner.intern("add")
        let jsonObject = try #require(sema.symbols.lookup(fqName: [jsonObjectName]))
        let builder = try #require(sema.symbols.lookup(fqName: [jsonObjectName, builderName]))
        let hasAddMember = sema.symbols.children(ofFQName: [jsonObjectName, builderName]).contains { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID) else { return false }
            return symbol.kind == .function && symbol.name == addName
        }
        #expect(hasAddMember, "JSONObject.Builder should declare add")

        let companion = try #require(sema.symbols.companionObjectSymbol(for: jsonObject))
        let companionFQName = try #require(sema.symbols.symbol(companion)?.fqName)
        let build = try #require(sema.symbols.children(ofFQName: companionFQName).first { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID) else { return false }
            return symbol.kind == .function && symbol.name == ctx.interner.intern("build")
        })
        let buildSignature = try #require(sema.symbols.functionSignature(for: build))
        let blockReceiverSymbol: SymbolID? = {
            guard let blockType = buildSignature.parameterTypes.last,
                  case let .functionType(blockFunctionType) = sema.types.kind(of: blockType),
                  let receiver = blockFunctionType.receiver,
                  case let .classType(classType) = sema.types.kind(of: receiver)
            else {
                return nil
            }
            return classType.classSymbol
        }()
        #expect(blockReceiverSymbol == builder, "build's lambda receiver should resolve to JSONObject.Builder")
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct EqualitySmartCastTests {
    private func expectClean(_ source: String, _ comment: String = "") throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(comment) got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func identityEqualityNarrowsWiderOperandInTrueBranch() throws {
        try expectClean("""
        open class Node {
            fun markPrev(prev: Any): Node {
                if (prev === this) return prev
                return Node()
            }
        }
        """)
    }

    @Test
    func identityInequalityNarrowsOnElsePath() throws {
        try expectClean("""
        open class Node {
            fun markPrev(prev: Any): Node {
                if (prev !== this) return Node()
                return prev
            }
        }
        """)
    }

    @Test
    func structuralEqualityNarrowsWiderOperand() throws {
        try expectClean("""
        open class Node
        fun markPrev(prev: Any, other: Node): Node {
            if (prev == other) return prev
            return other
        }
        """)
    }

    @Test
    func escapedBooleanNamesAreNotLiterals() throws {
        for (name, condition) in [
            ("true", "(x != null) == `true`"),
            ("false", "(x != null) != `false`"),
            ("true", "`true` == (x != null)"),
            ("false", "`false` != (x != null)"),
        ] {
            let source = """
            fun probe(x: String?, `\(name)`: Boolean): String {
                if (\(condition)) return x
                return ""
            }
            """
            let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
            let diagnostic = try #require(ctx.errorDiagnostics.first)
            let range = try #require(diagnostic.primaryRange)
            #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
        }
    }

    @Test
    func actualBooleanLiteralsStillNarrow() throws {
        try expectClean("""
        fun positive(x: String?, `true`: Boolean): String {
            if ((x != null) == true) return x
            return ""
        }
        fun negative(x: String?, `false`: Boolean): String {
            if (false != (x != null)) return x
            return ""
        }
        """)
    }

    @Test
    func unrelatedSidesDoNotNarrow() throws {
        let source = """
        open class Node
        open class Other
        fun probe(prev: Any, other: Other): Node {
            if (prev === other) return prev
            return Node()
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(
            ctx.diagnostics.hasError,
            "`prev === other` must not narrow `prev` to Node"
        )
    }

    @Test
    func branchNarrowingJoinsIntoPostIfFlowState() throws {
        // From ktor LockFreeLinkedList.markPrev: the true branch narrows `prev`
        // via `===` and the else branch via `as`; both leave `prev` at Node, so
        // the merge keeps it and `return prev` compiles.
        try expectClean("""
        class Atomic<T>(var v: T) {
            inline fun loop(action: (T) -> Unit) { action(v) }
            fun cas(a: T, b: T): Boolean = true
        }
        open class Node {
            val _prev = Atomic<Any>(this)
            fun removed(): Int = 1
            private fun findHead(): Node = this
            fun markPrev(): Node {
                _prev.loop { prev ->
                    val removedPrev = (if (prev === this) findHead() else (prev as Node)).removed()
                    if (_prev.cas(prev, removedPrev)) return prev
                }
                return this
            }
        }
        """)
    }

    @Test
    func oneSidedNarrowingDoesNotSurviveJoin() throws {
        // `prev` narrows to Node only on the true branch; after the if it is
        // still Any, so `return prev` must fail.
        let source = """
        open class Node {
            fun markPrev(prev: Any): Node {
                val x = if (prev === this) 1 else 2
                return prev
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "one-sided narrowing must not leak past the join")
    }
}
