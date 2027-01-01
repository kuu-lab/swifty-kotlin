@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct KClassConstructorsGetterTests {
    @Test(arguments: [false, true])
    func selectedPropertyAndSameNamedFunction(includeStdlib: Bool) throws {
        let fixture = try diffCaseSource("kclass_constructors.kt")
        let main = try #require(fixture.range(of: "fun main()"))
        let ctx = try kirContext(from: String(fixture[..<main.lowerBound]), includeStdlib: includeStdlib)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(ctx.symbol("kotlin.reflect.KClass.constructors"))
        #expect(sema.symbols.isSourceBackedSymbol(property) == includeStdlib)
        let link = try #require(sema.symbols.externalLinkName(for: property))
        #expect(link == "__kk_kclass_constructors")
        let abi = try #require(RuntimeABISpec.byName[link])
        #expect(abi.parameters.map(\.type) == [.intptr])
        #expect(abi.returnType == .intptr)
        #expect(!abi.isThrowing)

        let getter = ctx.interner.intern(link)
        for name in [
            "ctorLiteral", "ctorValue", "ctorGeneric", "ctorProjected",
            "ctorStar", "ctorIn", "ctorSafe", "ctorImplicit",
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body).filter { $0.callee == getter }
            #expect(calls.count == 1, "\(name)")
            let call = try #require(calls.first)
            #expect(call.symbol == property)
            #expect(call.arguments.count == 1)
            #expect(!call.canThrow)
            #expect(call.thrownResult == nil)
        }

        let function = try #require(ctx.symbol("sample.constructors"))
        for name in ["ctorFunction", "ctorTypedFunction", "ctorSafeFunction", "ctorImplicitFunction"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(kirCalls(to: function, in: body).count == 1, "\(name)")
            #expect(!kirCalls(in: body).contains { $0.callee == getter })
        }
    }
}
