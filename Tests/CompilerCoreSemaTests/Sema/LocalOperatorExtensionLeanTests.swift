@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalOperatorExtensionLeanTests {
    private func indexedAccessTypes(in ctx: CompilationContext) throws -> [TypeID] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        return ast.arena.exprs.enumerated().compactMap { index, expression in
            guard case .indexedAccess = expression else { return nil }
            return sema.bindings.exprType(for: ExprID(rawValue: Int32(index)))
        }
    }

    @Test
    func localExtensionOperatorIsAccepted() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        fun probe(slots: Slots, key: Key) {
            operator fun Slots.get(index: Key): Int = 1
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType])
    }

    @Test
    func inapplicableLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class InnerKey
        class OuterKey
        operator fun Slots.get(index: OuterKey): Boolean = true
        fun probe(slots: Slots, inner: InnerKey, outer: OuterKey) {
            operator fun Slots.get(index: InnerKey): Int = 1
            val fromLocal = slots[inner]
            val fromOuter = slots[outer]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.intType, sema.types.booleanType])
    }

    @Test
    func receiverMismatchedLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Other
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            operator fun Other.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

    @Test
    func hiddenLocalCandidateFallsThroughToOuterExtension() throws {
        let ctx = try semaContext(from: """
        class Slots
        class Key
        operator fun Slots.get(index: Key): Boolean = true
        fun probe(slots: Slots, key: Key) {
            @Deprecated("hidden", level = DeprecationLevel.HIDDEN)
            operator fun Slots.get(index: Key): Int = 2
            val value = slots[key]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(try indexedAccessTypes(in: ctx) == [sema.types.booleanType])
    }

}
