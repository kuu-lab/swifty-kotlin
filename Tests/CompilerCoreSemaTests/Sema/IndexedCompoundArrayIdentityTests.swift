@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IndexedCompoundArrayIdentityTests {
    @Test
    func starProjectedUserArrayUsesItsIndependentGetAndSet() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Array<T>(var value: Int) {
            operator fun get(index: Int): Int = value + index
            operator fun set(index: Int, next: Int) { value = next - index }
        }
        fun add(a: Array<*>): Int { a[1] += 2; return a[1] }
        fun times(a: Array<*>): Int { a[1] *= 2; return a[1] }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let assignments = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case .indexedCompoundAssign = ast.arena.exprs[index] else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(assignments.count == 2)
        for assignment in assignments {
            let get = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
            let set = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment)?.setCall.chosenCallee)
            #expect(sema.symbols.symbol(get)?.fqName == ["shadows", "Array", "get"].map(ctx.interner.intern))
            #expect(sema.symbols.symbol(set)?.fqName == ["shadows", "Array", "set"].map(ctx.interner.intern))
        }
    }

    @Test
    func canonicalStarProjectedArrayStillRejectsCompoundWrite() throws {
        _ = try semaContext(from: """
        fun invalid(a: Array<*>) { a[0] += 2 }
        """, expecting: [.error("KSWIFTK-SEMA-STAR-PROJECTED-WRITE", containing: "star-projected array")],
            includeStdlib: false)
    }
}
