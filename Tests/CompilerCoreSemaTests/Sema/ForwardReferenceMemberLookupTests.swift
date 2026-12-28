@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ForwardReferenceMemberLookupTests {
    @Test(arguments: [false, true])
    func precheckPublishesMemberOverloadAndInvokeTypesAcrossFiles(useFirst: Bool) throws {
        let declaring = """
        class Callable { operator fun invoke(): Boolean = true }
        class Box {
            val withArg = choose(1)
            val noArg = choose()
            val callable: Callable = Callable()
            val invoked = callable()
            fun choose(value: Int): String = "argument"
            fun choose(): Int = 7
        }
        """
        let using = """
        fun read(box: Box) {
            val text: String = box.withArg
            val number: Int = box.noArg
            val flag: Boolean = box.invoked
        }
        """
        let sources = useFirst ? [using, declaring] : [declaring, using]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, type) in [("Box.withArg", sema.types.stringType), ("Box.noArg", sema.types.intType),
                             ("Box.invoked", sema.types.booleanType)] {
            let property = try #require(ctx.symbol(name))
            #expect(sema.symbols.propertyType(for: property) == type)
        }
        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .call(callee, _, args, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "choose" else { continue }
            count += 1
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["Box", "choose"])
            #expect(signature.parameterTypes == (args.isEmpty ? [] : [sema.types.intType]))
            #expect(signature.returnType == (args.isEmpty ? sema.types.intType : sema.types.stringType))
        }
        #expect(count == 2)
    }
}
