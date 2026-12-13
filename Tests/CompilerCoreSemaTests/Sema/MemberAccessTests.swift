@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberPropertySmartCastTests {
    @Test(arguments: [
        "if (args.x != null) println(args.x.length)",
        "if (args.x == null) return; println(args.x.length)",
        "if (args.x != null && args.x.length > 0) println(args.x.length)",
        "requireNotNull(args.x); println(args.x.length)",
        "check(args.x != null); println(args.x.length)",
        "when (args.x) { null -> println(0); else -> println(args.x.length) }",
        "when { args.x != null -> println(args.x.length); else -> println(0) }",
        "while (flag) { if (args.x != null) println(args.x.length); break }",
        "val reader = { if (args.x != null) println(args.x.length) }; reader()",
        "fun read() { if (args.x != null) println(args.x.length) }; read()",
        "fun String.read() { if (args.x != null) println(args.x.length) }; \"reader\".read()",
        "if (flag) { var args = Args(null); args = Args(\"inner\") }; if (args.x != null) println(args.x.length)",
        "fun shadow(args: Args) { println(args.x) }; if (args.x != null) println(args.x.length)"
    ])
    func neverReassignedVarReceiver(body: String) throws {
        let ctx = try semaContext(from: """
        class Args(val x: String?)
        fun test(flag: Boolean) {
            var args = Args("hello")
            \(body)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func neverReassignedVarReceiverNestedAndTypeNarrowing() throws {
        let ctx = try semaContext(from: """
        class Inner(val x: Any?)
        class Outer(val inner: Inner?)
        fun test() {
            var outer = Outer(Inner("hello"))
            if (outer.inner != null && outer.inner.x is String) println(outer.inner.x.length)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (args.x != null) { args = Args(null); println(args.x.length) }",
        "if (args.x != null) { if (flag) args = Args(null); println(args.x.length) }",
        "if (args.x != null) { if (flag) { args = Args(null) }; println(args.x.length) }",
        "if (args.x != null) { when { flag -> args = Args(null); else -> println(0) }; println(args.x.length) }",
        "if (args.x != null) { while (flag) { args = Args(null); break }; println(args.x.length) }",
        "if (args.x != null) { do { println(args.x.length); args = Args(null) } while (flag) }",
        "if (args.x != null) { for (i in 0..1) { args = Args(null) }; println(args.x.length) }",
        "if (args.x != null) { try { args = Args(null) } finally { println(0) }; println(args.x.length) }",
        "val write = { args = Args(null) }; if (args.x != null) { write(); println(args.x.length) }",
        "if (args.x != null) { val write = { args = Args(null) }; write(); println(args.x.length) }",
        "val read = { if (args.x != null) println(args.x.length) }; args = Args(null); read()",
        "fun write() { args = Args(null) }; if (args.x != null) { write(); println(args.x.length) }",
        "fun String.write() { args = Args(null) }; if (args.x != null) { \"writer\".write(); println(args.x.length) }",
        "val writer = object { fun write() { args = Args(null) } }; if (args.x != null) { writer.write(); println(args.x.length) }",
        "class Writer { fun write() { args = Args(null) } }; if (args.x != null) { Writer().write(); println(args.x.length) }",
        "class Writer { fun write(value: Unit = run { args = Args(null) }) {} }; if (args.x != null) { Writer().write(); println(args.x.length) }",
        "class Writer(value: Unit = run { args = Args(null) }); if (args.x != null) { Writer(); println(args.x.length) }",
        "class Writer { constructor(value: Unit = kotlin.run { args = Args(null) }) {} }; if (args.x != null) { Writer(); println(args.x.length) }",
        "class Writer(value: Unit) { constructor() : this(kotlin.run { args = Args(null) }) }; if (args.x != null) { Writer(); println(args.x.length) }",
        "requireNotNull(args.x); args = Args(null); println(args.x.length)"
    ])
    func reassignedReceiverIsNotStable(body: String) throws {
        let ctx = try semaContext(from: """
        class Args(val x: String?)
        fun test(flag: Boolean) {
            var args = Args("hello")
            \(body)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }

    @Test(arguments: [
        "if (args.x != null) println(args.x.length)",
        "if (null != args.x) println(args.x.length)",
        "if (args.x == null) println(0) else println(args.x.length)",
        "if (!(args.x == null)) println(args.x.length)",
        "if (args.x != null && args.x.length > 0) println(args.x.length)",
        "requireNotNull(args.x); println(args.x.length)",
        "requireNotNull(args.x) { \"missing\" }; println(args.x.length)",
        "checkNotNull(args.x); println(args.x.length)",
        "checkNotNull(args.x) { \"missing\" }; println(args.x.length)",
        "require(args.x != null); println(args.x.length)",
        "check(args.x != null); println(args.x.length)",
        "if (args.x == null) return; println(args.x.length)",
        "when (args.x) { null -> println(0); else -> println(args.x.length) }",
        "when { args.x != null -> println(args.x.length); else -> println(0) }"
    ])
    func stableValNarrowing(body: String) throws {
        let ctx = try semaContext(from: """
        data class Args(val x: String?)
        fun test(args: Args) { \(body) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (outer.inner.x != null) println(outer.inner.x.length)",
        "requireNotNull(outer.inner.x); println(outer.inner.x.length)",
        "when (outer.inner.x) { null -> println(0); else -> println(outer.inner.x.length) }"
    ])
    func nestedPropertyChain(body: String) throws {
        let ctx = try semaContext(from: """
        class Inner(val x: String?)
        class Outer(val inner: Inner)
        fun test(outer: Outer) { \(body) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func typeCheckAndThisReceiver() throws {
        let ctx = try semaContext(from: """
        class Args(val x: Any?) {
            fun test() {
                if (this.x is String) println(this.x.length)
                when (this.x) { is String -> println(this.x.length); else -> println(0) }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (a.x != null) println(b.x.length)",
        "if (a.x != null) println(a.y.length)",
        "if (a.x != null) println(a.x.length); println(a.x.length)",
        "if (a.x != null) println(a.x.length) else println(a.x.length)",
        "if (a.x != null || b.x != null) println(a.x.length)",
        "if (a.x != null) requireNotNull(b.x); println(b.x.length)",
        "when (a.x) { null -> println(a.x.length); else -> println(0) }"
    ])
    func narrowingDoesNotLeak(body: String) throws {
        let ctx = try semaContext(from: """
        class Args(val x: String?, val y: String?)
        fun test(a: Args, b: Args) { \(body) }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }

    @Test(arguments: [
        "class Args(var x: String?)",
        "class Args { val x: String? get() = \"hello\" }",
        "open class Args { open val x: String? = \"hello\" }",
        "abstract class Args { abstract val x: String? }",
        "open class Base { open val x: String? = null }; open class Args : Base() { override val x: String? = \"hello\" }",
        "class Args { val x: String? by lazy { \"hello\" } }"
    ])
    func unstablePropertiesAreNotNarrowed(declaration: String) throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun test(args: Args) {
            if (args.x != null) println(args.x.length)
            requireNotNull(args.x)
            println(args.x.length)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0026" }.count == 2)
    }

    @Test func propertyChainRequiresStableIntermediateReceiver() throws {
        let ctx = try semaContext(from: """
        class Inner(val x: String?)
        class Outer(var inner: Inner)
        fun test(outer: Outer) {
            if (outer.inner.x != null) println(outer.inner.x.length)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }

    @Test func nullableIntermediateReceiver() throws {
        let ctx = try semaContext(from: """
        class Inner(val x: String?)
        class Outer(val inner: Inner?)
        fun test(outer: Outer) {
            if (outer.inner != null && outer.inner.x != null) println(outer.inner.x.length)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func sourceContractNarrowsMember() throws {
        let ctx = try semaContext(from: """
        import kotlin.contracts.*
        @OptIn(ExperimentalContracts::class)
        inline fun ensure(value: String?) {
            contract { returns() implies (value != null) }
            if (value == null) throw IllegalArgumentException("missing")
        }
        class Args(val x: String?)
        fun test(args: Args) {
            ensure(args.x)
            println(args.x.length)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func memberFlowMergeKeepsOnlyFactsOnBothPaths() {
        let analyzer = DataFlowAnalyzer()
        let types = TypeSystem()
        let type = types.stringType
        let first = DataFlowReference(root: SymbolID(rawValue: 1), properties: [SymbolID(rawValue: 3)])
        let second = DataFlowReference(root: SymbolID(rawValue: 2), properties: [SymbolID(rawValue: 3)])
        let flow = VariableFlowState(possibleTypes: [type], nullability: .nonNull, isStable: true)
        var lhs = DataFlowState()
        lhs[first] = flow
        lhs[second] = flow
        var rhs = DataFlowState()
        rhs[first] = flow
        let merged = analyzer.merge(lhs, rhs)
        #expect(merged[first] == flow)
        #expect(merged[second] == nil)
        #expect(merged.variables.isEmpty)
    }

    @Test func initBlockMemberValSmartCast() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        class Holder {
            val panel: JPanel
            init { panel = ActivePanel(); panel.fire("OK") }
            fun result(): String = panel.result
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func initBlockMemberValSmartCastAnonymousObject() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        class Holder {
            val panel: JPanel
            init {
                panel = object : ActivePanel() {}
                panel.fire("OK")
            }
            fun result(): String = panel.result
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func initBlockMemberValSmartCastExplicitThis() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        class Holder {
            val panel: JPanel
            init {
                this.panel = ActivePanel()
                this.panel.fire("OK")
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func initBlockMemberValSmartCastBranchJoinLUB() throws {
        let ctx = try semaContext(from: """
        interface Node
        open class Common : Node {
            fun extra(): String = "extra"
        }
        class LeafA : Common()
        class LeafB : Common()
        class Holder(flag: Boolean) {
            val node: Node
            init {
                if (flag) {
                    node = LeafA()
                } else {
                    node = LeafB()
                }
                node.extra()
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func initBlockMemberVarNotSmartCast() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        class Holder {
            var panel: JPanel = ActivePanel()
            init {
                panel = ActivePanel()
                panel.fire("OK")
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0024" }))
    }

    @Test func initBlockOpenMemberValNotSmartCast() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        open class BaseHolder {
            open val panel: JPanel
            init {
                panel = ActivePanel()
                panel.fire("OK")
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0024" }))
    }

    @Test func initBlockMemberValIncompatibleBranchJoinNotSmartCast() throws {
        let ctx = try semaContext(from: """
        interface JPanel { val result: String }
        open class ActivePanel : JPanel {
            override var result: String = ""
            fun fire(event: String) { result = event }
        }
        class PlainPanel : JPanel {
            override val result: String = "plain"
        }
        class Holder(flag: Boolean) {
            val panel: JPanel
            init {
                if (flag) {
                    panel = ActivePanel()
                } else {
                    panel = PlainPanel()
                }
                panel.fire("OK")
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0024" }))
    }
}

@Suite
struct MemberExtensionStringIndicesTests {
    @Test(arguments: [false, true])
    func memberStringExtensionResolvesBareIndicesAndCountIt(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
        }
        let ctx = try semaContext(from: """
        class Solver {
            private infix fun String.diff(other: String): Int = indices.count { this[it] != other[it] }
            fun run(): Int = "abc" diff "axc"
        }

        private infix fun String.topLevelDiff(other: String): Int = indices.count { this[it] != other[it] }
        fun topLevelRun(): Int = "abc" topLevelDiff "axc"
        """, emit: useArtifact ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sourcePath = try #require(ctx.options.inputs.first)
        let userErrors = ctx.diagnostics.diagnostics.filter { diagnostic in
            guard diagnostic.severity == .error,
                  let range = diagnostic.primaryRange
            else {
                return false
            }
            return ctx.sourceManager.path(of: range.start.file) == sourcePath
        }
        #expect(userErrors.isEmpty, "Unexpected diagnostics: \(userErrors)")

        func isUserSourceExpr(_ id: ExprID) -> Bool {
            guard let range = ast.arena.exprRange(id) else { return false }
            return ctx.sourceManager.path(of: range.start.file) == sourcePath
        }
        let itName = ctx.interner.intern("it")
        let itReferences = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id),
                  case let .nameRef(name, _) = ast.arena.expr(id),
                  name == itName,
                  sema.bindings.exprType(for: id) != nil
            else {
                return nil
            }
            return id
        }
        #expect(itReferences.count == 4)
        let unresolvedItTypes = itReferences.compactMap { id -> String? in
            guard let type = sema.bindings.exprType(for: id) else { return "<unbound>" }
            return type == sema.types.intType
                ? nil
                : sema.types.displayName(of: type, symbols: sema.symbols, interner: ctx.interner)
        }
        #expect(unresolvedItTypes.isEmpty, "Expected Int for every it, got: \(unresolvedItTypes)")

        let indicesName = ctx.interner.intern("indices")
        let indicesReferences = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id),
                  case let .nameRef(name, _) = ast.arena.expr(id),
                  name == indicesName,
                  sema.bindings.exprType(for: id) != nil
            else {
                return nil
            }
            return id
        }
        #expect(indicesReferences.count == 2)
        let indicesTypes = indicesReferences.map { id -> String in
            guard let type = sema.bindings.exprType(for: id) else { return "<unbound>" }
            return sema.types.displayName(of: type, symbols: sema.symbols, interner: ctx.interner)
        }
        #expect(indicesTypes == ["IntRange", "IntRange"], "indices types: \(indicesTypes)")
        #expect(indicesReferences.allSatisfy {
            sema.bindings.implicitReceiverMemberNames[$0] != nil
        })
        #expect(indicesReferences.allSatisfy {
            guard let symbol = sema.bindings.identifierSymbol(for: $0),
                  let receiver = sema.symbols.extensionPropertyReceiverType(for: symbol)
            else {
                return false
            }
            return sema.types.isSubtype(sema.types.stringType, receiver)
        })
    }
}

/// Regression test for stray debug output during regular member-call resolution.
///
/// A leftover debug `print("REGULAR ...")` pair in
/// `CallTypeChecker+MemberCallInferenceRegularResolution.swift` used to dump
/// candidate/chosen overload descriptions to the compiler's stdout whenever
/// user code called a member named `sumOf` / `sumBy` / `sumByDouble`. The
/// compiler must not interleave internal resolution traces with its regular
/// output channel.
@Suite
struct MemberCallResolutionStdoutSilenceTests {

    /// Redirects STDOUT to a pipe for the duration of `block` and returns
    /// everything written to it. Same capture pattern as RuntimePrintlnTests.
    private func captureStdout(_ block: () -> Void) -> String {
        let pipe = Pipe()
        let savedFD = dup(STDOUT_FILENO)
        fflush(nil)
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        block()
        fflush(nil)
        dup2(savedFD, STDOUT_FILENO)
        close(savedFD)
        pipe.fileHandleForWriting.closeFile()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    @Test
    func testSemaEmitsNoResolutionTraceForUserDefinedSumMembers() throws {
        let source = """
        package sample

        class Stats {
            fun sumOf(x: Int): Int = x * 2
            fun sumBy(x: Int): Int = x + 1
            fun sumByDouble(x: Double): Double = x
        }

        fun main() {
            val s = Stats()
            println(s.sumOf(21))
            println(s.sumBy(9))
            println(s.sumByDouble(1.5))
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        var semaError: Error?
        let output = captureStdout {
            do {
                try runSema(ctx)
            } catch {
                semaError = error
            }
        }
        if let semaError {
            Issue.record("Sema pipeline threw: \(semaError)")
        }
        #expect(
            !(ctx.diagnostics.hasError),
            "expected a clean type-check, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        // Other suites may run in parallel and share the process-wide stdout,
        // so assert on the specific trace prefix instead of full emptiness.
        #expect(
            !output.contains("REGULAR "),
            "member-call resolution leaked a debug trace to stdout: \(output)"
        )
    }
}
