@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorNominalIdentityTests {
    @Test
    func allocationAndReflectionUseTheSameNominalIdentity() throws {
        let ctx = try kirContext(from: """
        interface Marker
        open class Base(val n: Int)
        class Plain(n: Int) : Base(n), Marker
        data class Data(val n: Int) : Marker
        class Outer(val seed: Int) {
            inner class Inner(val value: Int = seed + 3) : Marker
        }
        fun regular(): Plain = Plain(5)
        fun data(): Data = Data(6)
        fun defaulted(o: Outer): Outer.Inner = o.Inner()
        fun safe(o: Outer?): Outer.Inner? = o?.Inner()
        fun explicit(o: Outer): Outer.Inner = o.Inner(7)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let arena = module.arena
        let interner = ctx.interner
        for (function, owner) in [
            ("regular", ["Plain"]), ("data", ["Data"]),
            ("defaulted", ["Outer", "Inner"]), ("safe", ["Outer", "Inner"]),
            ("explicit", ["Outer", "Inner"])
        ] {
            let ownerSymbol = try #require(sema.symbols.lookup(fqName: owner.map(interner.intern)))
            let identity = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: ownerSymbol, sema: sema, interner: interner
            )
            let encoded = RuntimeTypeCheckToken.encode(
                base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: identity
            )
            let body = try findKIRFunctionBody(named: function, in: module, interner: interner)
            let allocations = body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_object_new" else { return nil }
                return arguments
            }
            try #require(allocations.count == 1)
            try #require(allocations[0].count == 2)
            #expect(arena.expr(allocations[0][1]) == .intLiteral(identity))
            let metadata = body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "__kk_kclass_register_metadata" else { return nil }
                return arguments.first
            }
            #expect(metadata.filter { arena.expr($0) == .intLiteral(encoded) }.count == 1)
        }
    }
}
