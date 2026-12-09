@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CompoundAssignContextualArgumentTests {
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
        let ctx = try semaContext(from: """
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
        let ctx = makeContextFromSource("""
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
    func concreteArgumentsRetainOverloadSelection() throws {
        let ctx = try semaContext(from: """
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
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func conflictingExpectedTypesAreNotChosenArbitrarily() throws {
        let ctx = try semaContext(from: """
        class Sink {
            operator fun plusAssign(value: MutableMap<String, Boolean>) {}
            operator fun plusAssign(value: MutableMap<Int, Boolean>) {}
        }
        fun test() { val sink = Sink(); sink += mutableMapOf() }
        """, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.hasError)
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
        """)
    }

    @Test func binaryCompoundAssignRebindInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun plus(i: Int): Box = Box(null) }
        fun test() {
            var b = Box("hello")
            b += 1
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")])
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
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")])
    }

    @Test func incrementDecrementInvalidatesMemberSmartCast() throws {
        _ = try semaContext(from: """
        class Box(val s: String?) { operator fun inc(): Box = Box("next") }
        fun test() {
            var b = Box("hello")
            b++
            if (b.s != null) println(b.s.length)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")])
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
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")])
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
        """, expecting: [.error("KSWIFTK-SEMA-0026", containing: "Only safe")])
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
        """)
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
        """)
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
            expecting: [.error("KSWIFTK-SEMA-0468", containing: "Initializer type mismatch.")]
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
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])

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
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])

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
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])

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
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)])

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
        """)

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
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "fun probe() { val a = intArrayOf(1); a[0] = 2 }",
        "fun probe() { val l = mutableListOf(1); l[0] = 2 }",
        "fun probe() { val m = mutableMapOf(1 to 2); m[1] = 3 }",
    ])
    func mutableReceiverIsAccepted(source: String) throws {
        let ctx = try semaContext(from: source)
        #expect(!ctx.diagnostics.hasError)
    }
}
