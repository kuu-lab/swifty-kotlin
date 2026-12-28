@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedConstructorReferenceContractTests {
    @Test
    func selectsConstructorOwnerAcrossNestedAndInnerReceiverRoutes() throws {
        let ctx = try semaContext(from: """
        class Outer {
            class Nested(val n: Int)
            inner class Inner(val n: Int)
            fun implicit(): (Int) -> Inner = ::Inner
        }
        fun nested(): (Int) -> Outer.Nested = Outer::Nested
        fun bound(outer: Outer): (Int) -> Outer.Inner = outer::Inner
        fun unbound(): (Outer, Int) -> Outer.Inner = Outer::Inner
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nested = try #require(ctx.symbol("Outer.Nested"))
        let inner = try #require(ctx.symbol("Outer.Inner"))
        var nestedCount = 0
        var boundInnerCount = 0
        var unboundInnerCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .callableRef(_, member, _) = expr else { continue }
            let reference = ExprID(rawValue: Int32(index))
            let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
            #expect(sema.symbols.symbol(constructor)?.kind == .constructor)
            let owner = try #require(sema.symbols.parentSymbol(for: constructor))
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type),
                  case let .classType(result) = sema.types.kind(of: function.returnType)
            else {
                Issue.record("Expected constructor function type and nominal result")
                continue
            }
            #expect(result.classSymbol == owner)
            if ctx.interner.resolve(member) == "Nested" {
                #expect(owner == nested)
                #expect(function.params == [sema.types.intType])
                nestedCount += 1
            } else {
                #expect(owner == inner)
                if sema.bindings.isUnboundCallableRef(reference) {
                    unboundInnerCount += 1
                } else {
                    #expect(function.params == [sema.types.intType])
                    boundInnerCount += 1
                }
            }
        }
        #expect(nestedCount == 1)
        #expect(boundInnerCount == 2)
        #expect(unboundInnerCount == 1)
    }
}
