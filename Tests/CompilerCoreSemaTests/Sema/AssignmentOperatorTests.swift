@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct CompoundAssignContextualArgumentTests {
    private func makeContextFromMinimalCollectionSource(_ source: String) -> CompilationContext {
        let sources = ["""
        package kotlin

        class Pair<A, B> {}
        infix fun <A, B> A.to(other: B): Pair<A, B> { return Pair<A, B>() }
        """, """
        package kotlin.collections
        import kotlin.to

        class MutableMap<K, V> {}
        class Map<K, V> {}
        class ArrayDeque<E> {
            operator fun plusAssign(value: E) {}
        }
        fun <K, V> mutableMapOf(): MutableMap<K, V> { return MutableMap<K, V>() }
        fun <K, V> mutableMapOf(entry: kotlin.Pair<K, V>): MutableMap<K, V> { return MutableMap<K, V>() }
        fun <K, V> emptyMap(): Map<K, V> { return Map<K, V>() }
        \(source)
        """]
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { index in
            tempDir.appendingPathComponent("input\(index).kt").path
        }
        let ctx = makeCompilationContext(
            inputs: paths,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    private func userAssignments(in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            switch ast.arena.exprs[index] {
            case .compoundAssign, .memberCompoundAssign: return id
            default: return nil
            }
        }
    }

    @Test
    func emptyMapUsesReceiverElementType() throws {
        let ctx = makeContextFromMinimalCollectionSource("""

        class Holder {
            val scopes = ArrayDeque<MutableMap<String, Boolean>>()
            fun addScope() { scopes += mutableMapOf() }
        }
        val scopes = ArrayDeque<MutableMap<String, Boolean>>()
        fun test(holder: Holder) {
            val localScopes = ArrayDeque<MutableMap<String, Boolean>>()
            localScopes += mutableMapOf()
            scopes += mutableMapOf()
            holder.scopes += mutableMapOf()
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignments = try userAssignments(in: ctx)
        #expect(assignments.count == 4)
        for id in assignments {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("plusAssign"))
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.returnType == sema.types.unitType)
            let value: ExprID
            switch ast.arena.expr(id) {
            case let .compoundAssign(_, _, rhs, _), let .memberCompoundAssign(_, _, _, rhs, _):
                value = rhs
            default:
                Issue.record("Expected a user compound assignment")
                continue
            }
            let valueType = try #require(sema.bindings.exprType(for: value))
            guard case let .classType(map) = sema.types.kind(of: valueType) else {
                Issue.record("Expected an inferred MutableMap type")
                continue
            }
            #expect(map.args == [.invariant(sema.types.stringType), .invariant(sema.types.booleanType)])
        }
    }

    @Test
    func incompatibleMapIsRejected() throws {
        let arguments = [
            "mutableMapOf<Int, Boolean>()",
            "mutableMapOf<Nothing, Nothing>()",
            "mutableMapOf(1 to true)",
            "mutableMapOf(1 to null)",
            "wrong",
            "emptyMap<String, Boolean>()",
        ]
        let statements = arguments.flatMap { rhs in
            ["scopes", "holder.scopes"].map { "\($0) += \(rhs)" }
        }
        let functions = statements.enumerated().map { index, statement in
            """
            fun rejected\(index)() {
                val holder = Holder()
                val scopes = ArrayDeque<MutableMap<String, Boolean>>()
                val wrong = mutableMapOf<Int, Boolean>()
                \(statement)
            }
            """
        }.joined(separator: "\n")
        let ctx = makeContextFromMinimalCollectionSource("""
        class Holder { val scopes = ArrayDeque<MutableMap<String, Boolean>>() }
        \(functions)
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && ($0.code == "KSWIFTK-TYPE-0001" || $0.code == "KSWIFTK-SEMA-0002")
        }
        let ast = try #require(ctx.ast)
        let assignments = try userAssignments(in: ctx)
        #expect(assignments.count == statements.count)
        for id in assignments {
            let range = try #require(ast.arena.exprRange(id))
            #expect(errors.contains { diagnostic in
                diagnostic.primaryRange.map { range.contains($0) } == true
            }, "Missing rejection for assignment \(id)")
        }
    }

    @Test
    func incompatibleConcreteMapKeepsItsTypeAndIsDiagnosed() throws {
        let ctx = makeContextFromMinimalCollectionSource("""
        fun test() {
            val scopes = ArrayDeque<MutableMap<String, Boolean>>()
            scopes += mutableMapOf(1 to true)
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignment = try #require(userAssignments(in: ctx).first)
        let range = try #require(ast.arena.exprRange(assignment))
        #expect(ctx.diagnostics.diagnostics.contains { diagnostic in
            diagnostic.severity == .error
                && (diagnostic.code == "KSWIFTK-TYPE-0001" || diagnostic.code == "KSWIFTK-SEMA-0002")
                && diagnostic.primaryRange.map { range.contains($0) } == true
        })
        guard case let .compoundAssign(_, _, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected a local compound assignment")
            return
        }
        let valueType = try #require(sema.bindings.exprType(for: value))
        guard case let .classType(map) = sema.types.kind(of: valueType) else {
            Issue.record("Expected the incompatible concrete map type")
            return
        }
        #expect(map.args == [.invariant(sema.types.intType), .invariant(sema.types.booleanType)])
    }

    @Test
    func concreteArgumentsRetainOverloadSelection() throws {
        let ctx = makeContextFromMinimalCollectionSource("""

        class Sink {
            operator fun plusAssign(value: MutableMap<String, Boolean>) {}
            operator fun plusAssign(value: Int) {}
        }
        fun test() {
            val sink = Sink()
            sink += mutableMapOf()
            sink += mutableMapOf("x" to true)
            sink += 1
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func conflictingExpectedTypesAreNotChosenArbitrarily() throws {
        let ctx = makeContextFromMinimalCollectionSource("""

        class Sink {
            operator fun plusAssign(value: MutableMap<String, Boolean>) {}
            operator fun plusAssign(value: MutableMap<Int, Boolean>) {}
        }
        fun test() { val sink = Sink(); sink += mutableMapOf() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignment = try #require(userAssignments(in: ctx).first)
        let range = try #require(ast.arena.exprRange(assignment))
        #expect(ctx.diagnostics.diagnostics.contains { diagnostic in
            diagnostic.severity == .error && diagnostic.code == "KSWIFTK-SEMA-0002"
                && diagnostic.primaryRange.map { range.contains($0) } == true
        })
        #expect(sema.bindings.exprType(for: assignment) == sema.types.errorType)
        guard case let .compoundAssign(_, _, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected a local compound assignment")
            return
        }
        let valueType = try #require(sema.bindings.exprType(for: value))
        guard case let .classType(map) = sema.types.kind(of: valueType) else {
            Issue.record("Expected the ambiguous value to keep its original MutableMap type")
            return
        }
        #expect(map.args == [.invariant(sema.types.nothingType), .invariant(sema.types.nothingType)])
    }
}

/// KUU-4608: an in-place `plusAssign`/`minusAssign`/`timesAssign` call does not
/// rebind the local, so member smart casts on its stable receiver survive the
/// compound write. Writes that rebind the local (binary fallback, `++`/`--`,
/// plain assignment, deferred capture) and delegated locals stay conservative.
@Suite
struct CompoundAssignMemberSmartCastTests {
    @Test(arguments: [
        "b += 1",
        "b -= 1",
        "b *= 2"
    ])
    func inPlaceCompoundAssignPreservesMemberSmartCast(write: String) throws {
        _ = try semaContext(from: """
        class Box(val s: String?) {
            operator fun plusAssign(i: Int) {}
            operator fun minusAssign(i: Int) {}
            operator fun timesAssign(i: Int) {}
        }
        fun test() {
            var b = Box("hello")
            \(write)
            if (b.s != null) println(b.s.length)
            requireNotNull(b.s)
            println(b.s.length)
        }
        """, includeStdlib: true)
    }

    @Test func binaryCompoundAssignRebindInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun plus(i: Int): Box = Box(null) }
        fun test() {
            var b = Box("hello")
            b += 1
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")], includeStdlib: true)
    }

    @Test func plainReassignmentAfterInPlaceCompoundAssignInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun plusAssign(i: Int) {} }
        fun test() {
            var b = Box("hello")
            b += 1
            b = Box(null)
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")], includeStdlib: true)
    }

    @Test func incrementDecrementInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun inc(): Box = Box("next") }
        fun test() {
            var b = Box("hello")
            b++
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")], includeStdlib: true)
    }

    @Test func capturedInPlaceCompoundAssignInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun plusAssign(i: Int) {} }
        fun test() {
            var b = Box("hello")
            val write = { b += 1 }
            if (b.s != null) println(b.s.length)
            write()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")], includeStdlib: true)
    }

    // A delegated local re-evaluates `getValue` on every read, so it is never a
    // stable smart-cast receiver even without any reassignment; kotlinc rejects
    // the same program ("smart cast ... is impossible, because 's' is a
    // delegated property").
    @Test func delegatedLocalReceiverIsNotStable() throws {
        _ = try semaContext(from: """
        class Box(val s: String?)
        class BoxDelegate {
            operator fun getValue(thisRef: Any?, property: Any?): Box = Box("delegate")
            operator fun setValue(thisRef: Any?, property: Any?, value: Box) {}
        }
        fun test() {
            var b by BoxDelegate()
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")], includeStdlib: true)
    }
}

@Suite
struct CompoundAssignStableReceiverSmartCastTests {
    // KUU-4608: an in-place `plusAssign` mutates the receiver without rebinding
    // the captured local, so the stable member smart cast remains valid.
    @Test func inPlacePlusAssignKeepsCapturedMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?)
        operator fun Box.plusAssign(i: Int) {}
        fun test() {
            var b = Box("ok")
            b += 1
            fun read(): String {
                if (b.s != null) return b.s
                return "fail"
            }
            println(read())
        }
        """, includeStdlib: true)
    }

    @Test func inPlacePlusAssignKeepsDirectMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?)
        operator fun Box.plusAssign(i: Int) {}
        fun test() {
            var b = Box("ok")
            b += 1
            if (b.s != null) {
                val y: String = b.s
                println(y)
            }
        }
        """, includeStdlib: true)
    }

    // The `plus` fallback is `b = b.plus(1)`, an actual rebinding that can
    // replace the receiver, so the earlier member smart cast must stay invalid.
    @Test func plusFallbackStillInvalidatesMemberSmartCast() throws {
        _ = try semaContext(
            from: """
            class Box(val s: String?)
            operator fun Box.plus(i: Int): Box = this
            fun test() {
                var b = Box("ok")
                if (b.s != null) {
                    b += 1
                    val y: String = b.s
                    println(y)
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0468", containing: "Initializer type mismatch.")],
            includeStdlib: true
        )
    }
}

@Suite
struct UndefinedOperatorCompoundAssignRejectionTests {
    @Test
    func localVariableWithoutOperatorRejectsCompoundAssignment() throws {
        let ctx = try semaContext(from: """
        class C(val s: String)
        fun test() {
            var c = C("a")
            c += C("b")
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test
    func localVariableWithoutMultiplyOperatorRejectsTimesAssign() throws {
        let ctx = try semaContext(from: """
        class C(val s: String)
        fun test() {
            var c = C("a")
            c *= C("b")
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test
    func memberPropertyWithoutOperatorRejectsCompoundAssignment() throws {
        let ctx = try semaContext(from: """
        class C(val s: String)
        class Container(var item: C)
        fun test(container: Container) {
            container.item += C("b")
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test
    func indexedElementWithoutOperatorRejectsCompoundAssignment() throws {
        let ctx = try semaContext(from: """
        class C(val s: String)
        class CustomList {
            operator fun get(index: Int): C = C("a")
            operator fun set(index: Int, value: C) {}
        }
        fun test(list: CustomList) {
            list[0] += C("b")
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test
    func classWithPlusAssignAcceptsCompoundAssignment() throws {
        let ctx = try kirContext(from: """
        class C(var s: String) {
            operator fun plusAssign(other: C) {
                s += other.s
            }
        }
        fun test() {
            var c = C("a")
            c += C("b")
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

// KUU-3504: a custom `inc()` call reassigns a mutable local, so a prior
// assignment-based smart cast must not survive the increment expression.
@Suite
struct IncrementDecrementSmartCastInvalidationTests {
    private func context(for source: String) throws -> CompilationContext {
        return try semaContext(from: [source], includeStdlib: false)
    }

    @Test func postfixIncrementInvalidatesAssignmentNarrowing() throws {
        let ctx = try context(for: """
            interface Base
            class Derived : Base
            class Another : Base
            operator fun Base.inc(): Derived = Derived()

            fun box(): String {
                var i: Base
                i = Another()
                val j = i++
                return if (j is Another && i is Derived) "OK" else "fail"
            }

            fun prefixIncrement(): Boolean {
                var i: Base
                i = Another()
                ++i
                return i is Derived
            }

            fun postfixIncrementDoesNotKeepOperatorResultNarrowing(): Boolean {
                var i: Base
                i = Another()
                i++
                return i is Another
            }
            """)

        let impossibleChecks = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0415" }
        #expect(impossibleChecks.isEmpty, "Unexpected impossible `is` check after `i++`: \(impossibleChecks)")
    }
}

/// `list[0] = v`, `map[k] = v` and `str[0] = c` must be rejected at compile
/// time (no `set` operator) instead of reaching the built-in array fallback
/// and panicking at runtime (KUU-2977).
@Suite
struct ReadOnlyIndexedAssignTests {
    @Test(arguments: [
        "fun probe() { val l = listOf(1); l[0] = 2 }",
        "fun probe() { val m = mapOf(1 to 2); m[1] = 3 }",
        "fun probe() { val s = \"ab\"; s[0] = 'x' }",
    ])
    func readOnlyReceiverIsRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "fun probe() { val a = intArrayOf(1); a[0] = 2 }",
        "fun probe() { val l = mutableListOf(1); l[0] = 2 }",
        "fun probe() { val m = mutableMapOf(1 to 2); m[1] = 3 }",
    ])
    func mutableReceiverIsAccepted(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }
}
