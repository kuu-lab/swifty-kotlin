@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspendCoroutineDeclarationIdentityTests {
    @Test
    func lexicalDeclarationsRetainTheirOwnCallAndLambdaTypes() throws {
        let ctx = try semaContext(from: """
        package sample
        fun suspendCoroutine(block: (Int) -> Int): Int = block(7)
        fun user(): Int = suspendCoroutine { x -> x + 1 }
        fun shadow(suspendCoroutine: (Int) -> Int): Int = suspendCoroutine(7)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("suspendCoroutine")
        var functions = 0
        var values = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == name, args.count == 1
            else { continue }
            if case .lambdaLiteral = ast.arena.expr(args[0].expr) {
                let selected = try #require(sema.bindings.callBindings[id]?.chosenCallee)
                #expect(sema.symbols.symbol(selected)?.fqName == [ctx.interner.intern("sample"), name])
                let lambdaType = try #require(sema.bindings.exprTypes[args[0].expr])
                guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                    Issue.record("Expected ordinary lambda type")
                    continue
                }
                #expect(function.params == [sema.types.intType])
                #expect(function.returnType == sema.types.intType)
                functions += 1
            } else {
                guard case .localValue = sema.bindings.callableTarget(for: id) else {
                    Issue.record("Expected lexical function-valued parameter")
                    continue
                }
                values += 1
            }
        }
        #expect(functions == 1)
        #expect(values == 1)

        let intrinsicFQName = ["kotlin", "coroutines", "intrinsics", "suspendCoroutineUninterceptedOrReturn"]
            .map(ctx.interner.intern)
        let intrinsic = try #require(sema.symbols.lookupAll(fqName: intrinsicFQName).first { id in
            sema.symbols.symbol(id)?.kind == .function
        })
        let info = try #require(sema.symbols.symbol(intrinsic))
        #expect(info.flags.contains([.inlineFunction, .suspendFunction]))
        let signature = try #require(sema.symbols.functionSignature(for: intrinsic))
        #expect(signature.isSuspend)
        let parameter = try #require(signature.typeParameterSymbols.first)
        #expect(sema.types.kind(of: signature.returnType) == .typeParam(TypeParamType(
            symbol: parameter, nullability: .nonNull
        )))
        let block = try #require(signature.parameterTypes.first)
        guard case let .functionType(blockType) = sema.types.kind(of: block) else {
            Issue.record("Expected the intrinsic's continuation callback type")
            return
        }
        let continuation = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "coroutines", "Continuation"].map(ctx.interner.intern)
        ))
        let continuationArgument = try #require(blockType.params.first)
        #expect(sema.types.kind(of: continuationArgument) == .classType(ClassType(
            classSymbol: continuation, args: [.invariant(signature.returnType)], nullability: .nonNull
        )))
        #expect(blockType.returnType == sema.types.nullableAnyType)
    }
}
