@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct CompoundAssignmentScopeLeanTests {
    @Test
    func callableDoesNotHideOuterProperty() throws {
        let ctx = try semaContext(from: """
        var counter: Int = 0
        class Outer {
            fun counter(value: Int): Int = value
            inner class Inner {
                init { counter += 5 }
            }
        }
        """, includeStdlib: false)
        try assertOnlyCompoundAssignment(in: ctx, bindsTo: ["counter"])
    }

    @Test(arguments: [false, true])
    func explicitlyImportedObjectPropertyBindsUnderItsImportedName(aliased: Bool) throws {
        let name = aliased ? "counter" : "value"
        let alias = aliased ? " as counter" : ""
        let ctx = try semaContext(from: """
        import Host.value\(alias)
        object Host { var value: Int = 0 }
        fun update() { \(name) += 1 }
        """, includeStdlib: false)
        try assertOnlyCompoundAssignment(in: ctx, bindsTo: ["Host", "value"])
    }

    @Test
    func sameNamedCallableDoesNotExcludeAnExplicitlyImportedObjectProperty() throws {
        let ctx = try semaContext(from: """
        import Host.value as counter
        object Host { var value: Int = 0 }
        fun counter(value: Int): Int = value
        fun update() { counter += 1 }
        """, includeStdlib: false)
        try assertOnlyCompoundAssignment(in: ctx, bindsTo: ["Host", "value"])
    }

    @Test
    func inheritedImplicitPropertyTakesPriorityOverTopLevelProperty() throws {
        let ctx = try semaContext(from: """
        var value: Int = 0
        open class Base { protected var value: Int = 0 }
        class Derived : Base() {
            fun update() { value += 1 }
        }
        """, includeStdlib: false)
        try assertOnlyCompoundAssignment(in: ctx, bindsTo: ["Base", "value"])
    }

    @Test
    func dslHiddenReceiverDiagnosesUnqualifiedWrite() throws {
        _ = try semaContext(from: """
        @DslMarker annotation class Marker
        @Marker class Outer {
            var counter: Int = 0
            fun update() {
                inInner {
                    this@Outer.counter += 1
                    counter += 2
                }
            }
        }
        @Marker class Inner
        fun inInner(block: Inner.() -> Unit) { Inner().block() }
        """, expecting: [
            .error("KSWIFTK-SEMA-DSLMARKER", containing: "outer receiver")
        ], bundledStdlibFiles: ["kotlin/DslMarker.kt"])
    }

    @Test
    func inaccessibleImplicitPropertyKeepsVisibilityDiagnostic() throws {
        _ = try semaContext(from: """
        class Secret { private var counter: Int = 0 }
        fun Secret.update() { counter += 1 }
        """, expecting: [
            .error("KSWIFTK-SEMA-0040", containing: "'counter'")
        ], includeStdlib: false)
    }

    private func assertOnlyCompoundAssignment(in ctx: CompilationContext, bindsTo path: [String]) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignments = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case .compoundAssign = ast.arena.expr(id) else { return nil }
            return id
        }
        #expect(assignments.count == 1)
        let assignment = try #require(assignments.first)
        let expected = try #require(sema.symbols.lookup(fqName: path.map(ctx.interner.intern)))
        #expect(sema.bindings.identifierSymbol(for: assignment) == expected)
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

struct NullableStringCompoundAssignTests {
    @Test(arguments: ["local", "member", "indexed"], ["String?", "Any?"])
    func onlyNullableStringAcceptsArbitraryConcatenation(context: String, elementType: String) throws {
        let operation = switch context {
        case "member": "holder.value += 42"
        case "indexed": "slots[0] += 42"
        default: "var value: \(elementType) = null; value += 42; val normalized: String = value"
        }
        let ctx = try semaContext(
            from: """
        class Holder(var value: \(elementType))
        class Slots {
            operator fun get(index: Int): \(elementType) = null
            operator fun set(index: Int, value: \(elementType)) {}
        }
        fun test(holder: Holder, slots: Slots) { \(operation) }
        """,
            expecting: elementType == "String?" ? [] : [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError == (elementType != "String?"), "\(ctx.diagnostics.diagnostics)")
        if elementType != "String?" {
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }

    @Test(arguments: ["String", "String?"])
    func resolvedConcatenationUsesItsDeclaredResultType(resultType: String) throws {
        let result = resultType == "String" ? "\"joined\"" : "null"
        try withTemporaryFile(contents: """
        operator fun String?.plus(other: Int): \(resultType) = \(result)
        fun test() {
            var value: String? = null
            value += 42
            val normalized: String = value
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == (resultType == "String?"), "\(ctx.diagnostics.diagnostics)")
        }
    }
}
