@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SafeJoinToStringDeclarationTests {
    @Test
    func userNamedArgumentsAreNotReplacedWithCollectionDefaults() throws {
        let ctx = try kirContext(from: """
        class Box {
            fun joinToString(limit: Int, b: Int, c: Int): Int = limit * 100 + b * 10 + c
        }
        fun customSafe(box: Box?): Int? = box?.joinToString(limit=1,b=2,c=3)
        fun customDirect(box: Box): Int = box.joinToString(limit=1,b=2,c=3)
        fun customPositional(box: Box?): Int? = box?.joinToString(1,2,3)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selected = try #require(sema.symbols.lookup(
            fqName: ["Box", "joinToString"].map(ctx.interner.intern)
        ))
        for name in ["customSafe", "customDirect", "customPositional"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { $0.symbol == selected })
            #expect(call.arguments.count == 4)
            let values = call.arguments.dropFirst().compactMap { operand -> Int64? in
                guard case let .intLiteral(value) = module.arena.expr(operand) else { return nil }
                return value
            }
            #expect(values == [1, 2, 3])
            if name != "customDirect" {
                #expect(body.contains { instruction in
                    if case .jumpIfNotNull = instruction { return true }
                    return false
                })
            }
        }
    }
}
