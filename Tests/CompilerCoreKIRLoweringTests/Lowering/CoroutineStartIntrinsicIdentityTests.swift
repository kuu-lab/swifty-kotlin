@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineStartIntrinsicIdentityTests {
    @Test
    func ordinaryStartCoroutineOverloadsKeepTheirSelectedCall() throws {
        let ctx = try kirContext(from: """
        package sample
        fun startCoroutineUninterceptedOrReturn(first: Int, second: Int): Int = first + second + 100
        fun startCoroutineUninterceptedOrReturn(first: Int, second: Int, third: Int): Int =
            first + second + third + 200
        suspend fun independent(): Int = 7
        fun ordinaryTwo(): Int = startCoroutineUninterceptedOrReturn(1, 2)
        fun ordinaryThree(): Int = startCoroutineUninterceptedOrReturn(3, 4, 5)
        fun startCoroutineUninterceptedOrReturn(block: suspend () -> Int, marker: Int): Int = marker + 300
        fun ordinaryCallable(): Int {
            val block: suspend () -> Int = { 7 }
            return startCoroutineUninterceptedOrReturn(block, 6)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selectedSymbols = Set(sema.symbols.lookupAll(
            fqName: ["sample", "startCoroutineUninterceptedOrReturn"].map(ctx.interner.intern)
        ))
        #expect(selectedSymbols.count == 3)

        func calls(in caller: String, withArity arity: Int) throws -> [SymbolID] {
            let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
            return function.body.compactMap { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                      let symbol, selectedSymbols.contains(symbol), args.count == arity
                else { return nil }
                return symbol
            }
        }

        let callers = [("ordinaryTwo", 2), ("ordinaryThree", 3), ("ordinaryCallable", 2)]
        let before = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(before.allSatisfy { $0.count == 1 })
        #expect(Set(before.flatMap { $0 }).count == 3)

        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let after = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(after == before)
    }
}
