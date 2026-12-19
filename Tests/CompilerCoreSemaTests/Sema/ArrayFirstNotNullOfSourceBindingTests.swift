@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ArrayFirstNotNullOfSourceBindingTests {
    @Test
    func arrayReceiverBindsSourceBackedArrayFirstNotNullOf() throws {
        let ctx = try semaContext(from: """
        fun pick(values: Array<String>): Int = values.firstNotNullOf { it.toIntOrNull() }

        fun pickProjected(values: Array<out String?>): String = values.firstNotNullOf { it }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ids = memberCallExprIDs(
            named: "firstNotNullOf",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 2)
        let expectedFQName = ["kotlin", "collections", "firstNotNullOf"].map { ctx.interner.intern($0) }
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = binding.chosenCallee
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName == expectedFQName)
            let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(receiver)) else {
                Issue.record("Expected a class receiver, got \(sema.types.kind(of: receiver))")
                continue
            }
            let receiverSymbol = try #require(sema.symbols.symbol(receiverClass.classSymbol))
            #expect(ctx.interner.resolve(receiverSymbol.name) == "Array")
        }
    }
}
