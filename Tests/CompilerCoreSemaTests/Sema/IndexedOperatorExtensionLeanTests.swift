@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IndexedOperatorExtensionLeanTests {

    @Test
    func indexedReadKeepsLocalAndApplicableDispatchReceiverPriority() throws {
        let ctx = try semaContext(from: """
        class Slots
        class OuterKey
        class InnerKey

        fun <T, R> inScope(receiver: T, body: T.() -> R): R = receiver.body()
        operator fun Slots.get(index: OuterKey): Boolean = true

        class Inner {
            operator fun Slots.get(index: InnerKey): Int = 1
        }

        class Outer {
            operator fun Slots.get(index: OuterKey): Long = 1L
            operator fun Slots.set(index: OuterKey, value: Int) {}

            fun read(slots: Slots, outer: OuterKey, inner: InnerKey, scope: Inner) {
                inScope(scope) {
                    val fromOuter = slots[outer]
                    val fromInner = slots[inner]
                    slots[outer] = 1
                    operator fun Slots.get(index: InnerKey): Char = 'a'
                    val fromLocal = slots[inner]
                }
            }
        }

        fun readScoped(slots: Slots, key: OuterKey) = slots[key]
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let readTypes = ast.arena.exprs.enumerated().compactMap { index, expression -> TypeID? in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
        #expect(readTypes == [
            sema.types.longType, sema.types.intType, sema.types.charType, sema.types.booleanType,
        ])
        let set = try #require(firstExprID(in: ast) { _, expression in
            if case .indexedAssign = expression { return true }
            return false
        })
        let setter = try #require(sema.bindings.callBinding(for: set)?.chosenCallee)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: setter))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Outer"))
    }
}
