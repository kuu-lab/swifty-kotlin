#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InnerClassOuterOpenPropertyReadTests {
    @Test(arguments: [
        ("inner class I { fun probe() = r }", "A"),
        ("inner class I { inner class J { fun probe() = r } }", "A"),
        ("inner class I : A() { fun probe() = r }", "I"),
    ])
    func bareOpenPropertyReadDispatchesOnTheOwningInstance(member: String, receiverClass: String) throws {
        let ctx = try kirContext(from: """
        open class A {
            open val r: IntRange get() = 1..1
            \(member)
        }
        class B : A() { override val r: IntRange get() = 2..2 }
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)

        let receiver = try #require(body.lazy.compactMap { instruction -> KIRExprID? in
            guard case let .virtualCall(_, _, receiver, _, _, _, _, _) = instruction else { return nil }
            return receiver
        }.first, "\(body)")
        let type = try #require(module.arena.exprType(receiver))
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            Issue.record("Receiver is not a class instance: \(sema.types.kind(of: type))")
            return
        }
        let symbol = try #require(sema.symbols.symbol(classType.classSymbol))
        #expect(ctx.interner.resolve(symbol.name) == receiverClass)
    }
}
#endif
