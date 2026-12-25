@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableDefaultArgumentExtensionResolutionTests {
    @Test(arguments: ["String", "Box"])
    func nullableExtensionsWithOmittedArgumentsKeepTheirDeclarations(receiver: String) throws {
        let ctx = try semaContext(from: """
            package probe
            class Box
            fun \(receiver)?.toString(format: Int = 7): Int = format
            fun \(receiver)?.hashCode(vararg format: Int): String = "local"
            fun text(s: \(receiver)?): Int = s.toString()
            fun hash(s: \(receiver)?): String = s.hashCode()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        for (name, result, isVararg) in [
            ("toString", sema.types.intType, false),
            ("hashCode", sema.types.stringType, true),
        ] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner).first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(selected.fqName.map(ctx.interner.resolve) == ["probe", name])
            #expect(binding.parameterMapping.isEmpty)
            #expect(signature.parameterTypes.count == 1)
            #expect(signature.valueParameterIsVararg == [isVararg])
            #expect(signature.valueParameterHasDefaultValues == [!isVararg])
            #expect(sema.bindings.exprType(for: call) == result)
        }
    }

    @Test func requiredParametersAndSafeCallsPreserveNullableAnyBehavior() throws {
        let ctx = try semaContext(from: """
            package probe
            fun String?.toString(format: Int): Int = format
            fun String?.hashCode(format: Int): String = "local"
            fun text(s: String?): String = s.toString()
            fun hash(s: String?): Int = s.hashCode()
            fun explicitText(s: String?): Int = s.toString(2)
            fun explicitHash(s: String?): String = s.hashCode(2)
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        for name in ["toString", "hashCode"] {
            let calls = memberCallExprIDs(named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner)
            #expect(calls.count == 2)
            for call in calls {
                guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
                    Issue.record("Expected member call")
                    continue
                }
                if args.isEmpty {
                    #expect(sema.bindings.callBinding(for: call) == nil)
                    #expect(sema.bindings.exprType(for: call) == (name == "toString" ? sema.types.stringType : sema.types.intType))
                } else {
                    let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                    #expect(sema.symbols.symbol(selected)?.fqName.map(ctx.interner.resolve) == ["probe", name])
                }
            }
        }

        let safe = try semaContext(from: """
            package probe
            fun String?.toString(format: Int = 7): Int = format
            fun String?.hashCode(vararg format: Int): String = "local"
            fun text(s: String?): String? = s?.toString()
            fun hash(s: String?): Int? = s?.hashCode()
            """, includeStdlib: false)
        let safeAST = try #require(safe.ast)
        let safeSema = try #require(safe.sema)
        var count = 0
        for (index, expression) in safeAST.arena.exprs.enumerated() {
            guard case let .safeMemberCall(_, name, _, _, _) = expression else { continue }
            let id = ExprID(rawValue: Int32(index))
            let selected = try #require(safeSema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(safeSema.symbols.symbol(selected)?.fqName.map(safe.interner.resolve) == ["kotlin", "Any", safe.interner.resolve(name)])
            count += 1
        }
        #expect(count == 2)
    }
}
