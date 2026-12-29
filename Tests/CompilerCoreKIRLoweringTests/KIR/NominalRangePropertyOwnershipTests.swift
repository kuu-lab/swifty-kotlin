@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NominalRangePropertyOwnershipTests {
    @Test
    func selectedUserNominalRangeGetterOwnsUnmarkedObject() throws {
        let ctx = makeContextFromSource("""
        package kotlin.ranges
        class IntRange(val seed: Int) {
            val first: Int get() = seed + 17
            val last: Int get() = seed + 23
            val step: Int get() = seed + 31
        }
        fun typed(r: IntRange): Int = r.first + r.last + r.step
        fun constructed(): Int = IntRange(5).first
        fun safe(r: IntRange?): Int? = r?.last
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let checks = [("typed", ["first", "last", "step"]), ("constructed", ["first"]), ("safe", ["last"])]
        for (name, properties) in checks {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            for propertyName in properties {
                let property = try #require(sema.symbols.lookup(
                    fqName: ["kotlin", "ranges", "IntRange", propertyName].map(ctx.interner.intern)
                ))
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let call = try #require(kirCalls(to: getter, in: body).first)
                #expect(call.arguments.count == 1)
                #expect(kirCalls(to: getter, in: body).count == 1)
            }
        }
    }
}
