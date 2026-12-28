@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumSelectedFunctionIdentityTests {
    @Test
    func selectedFunctionsNamedLikeEnumPropertiesSurviveBothLowerings() throws {
        let ctx = try kirContext(from: """
        package sample
        enum class E { A, B }
        class Holder {
            enum class Nested { A, B }
        }
        fun nestedEntry(): Holder.Nested = Holder.Nested.B
        fun E.name(): String = "user-name"
        fun E.ordinal(): Int = 123
        fun directName(): String = E.A.name()
        fun directOrdinal(): Int = E.B.ordinal()
        fun dynamicName(e: E): String = e.name()
        fun dynamicOrdinal(e: E): Int = e.ordinal()
        fun controlName(): String = E.B.name
        fun controlOrdinal(): Int = E.B.ordinal
        fun dynamicPropertyName(e: E): String = e.name
        fun dynamicPropertyOrdinal(e: E): Int = e.ordinal
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let name = try #require(sema.symbols.lookup(fqName: ["sample", "name"].map(ctx.interner.intern)))
        let ordinal = try #require(sema.symbols.lookup(fqName: ["sample", "ordinal"].map(ctx.interner.intern)))

        func checkSelectedCalls() throws {
            for (functionName, selected) in [
                ("directName", name), ("dynamicName", name),
                ("directOrdinal", ordinal), ("dynamicOrdinal", ordinal),
            ] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 1
                })
            }
            for functionName in ["controlName", "controlOrdinal", "dynamicPropertyName", "dynamicPropertyOrdinal"] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(!function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == name || symbol == ordinal
                })
            }
        }

        try checkSelectedCalls()
        let nestedEntry = try #require(sema.symbols.lookup(fqName: ["sample", "Holder", "Nested", "B"].map(ctx.interner.intern)))
        let nestedFunction = try findKIRFunction(named: "nestedEntry", in: module, interner: ctx.interner)
        let reference = try #require(nestedFunction.body.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                  symbol == nestedEntry else { return nil }
            return result
        }.first)
        #expect(module.arena.expr(reference) == .symbolRef(nestedEntry))
        #expect(nestedFunction.body.contains {
            if case let .returnValue(value) = $0 { return value == reference }
            return false
        })
        let passContext = KIRContext(
            diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema
        )
        try DataEnumSealedSynthesisPass().run(module: module, ctx: passContext)
        try EnumNameAccessLoweringPass().run(module: module, ctx: passContext)
        try checkSelectedCalls()
    }
}
