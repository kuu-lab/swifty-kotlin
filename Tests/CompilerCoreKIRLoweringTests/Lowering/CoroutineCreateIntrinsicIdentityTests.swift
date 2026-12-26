@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineCreateIntrinsicIdentityTests {
    @Test
    func ordinaryCreateCoroutineOverloadsKeepTheirSelectedCall() throws {
        let ctx = try kirContext(from: """
        package sample
        fun createCoroutineUnintercepted(block: suspend () -> Int, marker: Int): Int = marker + 100
        fun createCoroutineUnintercepted(block: suspend () -> Int, first: Int, second: Int): Int =
            first + second + 200
        fun ordinaryTwo(): Int {
            val block: suspend () -> Int = { 7 }
            return createCoroutineUnintercepted(block, 3)
        }
        fun ordinaryThree(): Int {
            val block: suspend () -> Int = { 7 }
            return createCoroutineUnintercepted(block, 4, 5)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selectedSymbols = Set(sema.symbols.lookupAll(
            fqName: ["sample", "createCoroutineUnintercepted"].map(ctx.interner.intern)
        ))
        #expect(selectedSymbols.count == 2)

        func calls(in caller: String, withArity arity: Int) throws -> [SymbolID] {
            let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
            return function.body.compactMap { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                      let symbol, selectedSymbols.contains(symbol), args.count == arity
                else { return nil }
                return symbol
            }
        }

        let callers = [("ordinaryTwo", 2), ("ordinaryThree", 3)]
        let before = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(before.allSatisfy { $0.count == 1 })
        #expect(Set(before.flatMap { $0 }).count == 2)
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(try callers.map { try calls(in: $0.0, withArity: $0.1) } == before)
    }
}
