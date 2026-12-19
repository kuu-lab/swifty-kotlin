#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstructorThisReceiverResolutionTests {
    @Test
    func compatibleExtensionReceiverWinsBeforeItsCompanion() throws {
        let ctx = try semaContext(from: """
        interface Input
        open class Target(input: Input)
        class Preferred : Input {
            companion object : Input
        }
        fun Preferred.test() {
            object : Target(this) {}
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisIndex = try #require(ast.arena.exprs.firstIndex { expression in
            if case .thisRef(label: nil, _) = expression { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ExprID(rawValue: Int32(thisIndex))))
        let preferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Preferred")]))

        if case let .classType(receiver) = sema.types.kind(of: type) {
            #expect(receiver.classSymbol == preferred)
        } else {
            Issue.record("Expected the extension receiver type for the constructor argument.")
        }
    }

}
#endif
