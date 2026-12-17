@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
        ], includeStdlib: false)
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
