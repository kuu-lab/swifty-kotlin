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

    @Test(arguments: [
        ("<T>", "T", "String", "Box"),
        ("<T : CharSequence>", "T", "String", "String"),
        ("<T>", "List<T>", "List<Int>", "List<String>"),
    ])
    func genericNullableReceiverApplicabilityUsesSubstitution(
        typeParameters: String, receiver: String, text: String, hash: String
    ) throws {
        let ctx = try semaContext(from: """
            package probe
            class Box
            fun \(typeParameters) \(receiver)?.toString(): Int = 42
            fun \(typeParameters) \(receiver)?.hashCode(): String = "local"
            fun a(value: \(text)?): Int = value.toString()
            fun b(value: \(hash)?): String = value.hashCode()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        for (name, result) in [("toString", sema.types.intType), ("hashCode", sema.types.stringType)] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner).first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", name])
            #expect(!signature.typeParameterSymbols.isEmpty)
            #expect(binding.parameterMapping.isEmpty)
            #expect(sema.bindings.exprType(for: call) == result)
        }
    }

    @Test func genericBoundsAndRequiredArgumentsDoNotSuppressBuiltinFallback() throws {
        let ctx = try semaContext(from: """
            package probe
            class Box
            fun <T : CharSequence> T?.toString(): Int = 42
            fun <T> T?.hashCode(value: Int): String = "local"
            fun a(value: Box?): String = value.toString()
            fun b(value: String?): Int = value.hashCode()
            fun c(value: String?): String = value.hashCode(4)
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let text = try #require(memberCallExprIDs(named: "toString", in: ast, path: path, ctx: ctx, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: text) == nil)
        #expect(sema.bindings.exprType(for: text) == sema.types.stringType)
        for call in memberCallExprIDs(named: "hashCode", in: ast, path: path, ctx: ctx, interner: ctx.interner) {
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected member call")
                continue
            }
            if args.isEmpty {
                #expect(sema.bindings.callBinding(for: call) == nil)
                #expect(sema.bindings.exprType(for: call) == sema.types.intType)
            } else {
                let binding = try #require(sema.bindings.callBinding(for: call))
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", "hashCode"])
            }
        }
    }

    @Test func ordinaryResolutionRanksViableGenericAndConcreteNullableExtensions() throws {
        let ctx = try semaContext(from: """
            package probe
            class Box
            fun Any?.toString(): String = "general"
            fun <T : CharSequence> T?.toString(): Int = 42
            fun a(value: String?): Int = value.toString()
            fun b(value: Box?): String = value.toString()
            fun c(value: String?): String? = value?.toString()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let calls = memberCallExprIDs(named: "toString", in: ast, path: path, ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        var results: Set<TypeID> = []
        for call in calls {
            let b = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: b.chosenCallee))
            #expect(sema.symbols.symbol(b.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", "toString"])
            results.insert(signature.returnType)
        }
        #expect(results == [sema.types.intType, sema.types.stringType])
        let safe = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .safeMemberCall = ast.arena.expr($0) { return true }
            return false
        })
        let member = try #require(sema.bindings.callBinding(for: safe)?.chosenCallee)
        #expect(sema.symbols.symbol(member)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Any", "toString"])
    }

    @Test(arguments: ["<T>", "<T : Any?>"])
    func bareTypeParameterMayInferNullableReceiver(typeParameters: String) throws {
        let ctx = try semaContext(from: """
            package probe
            class Box
            fun \(typeParameters) T.toString(): Int = 42
            fun \(typeParameters) T.hashCode(): String = "local"
            fun a(value: String?): Int = value.toString()
            fun b(value: Box?): String = value.hashCode()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        for (name, type) in [("toString", sema.types.intType), ("hashCode", sema.types.stringType)] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner).first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", name])
            #expect(sema.bindings.exprType(for: call) == type)
            #expect(binding.substitutedTypeArguments.count == 1)
            #expect(sema.types.nullability(of: try #require(binding.substitutedTypeArguments.first)) == .nullable)
        }
    }

    @Test(arguments: ["T", "List<T>"])
    func nonnullableReceiverConstraintsStillUseBuiltinFallback(receiver: String) throws {
        let ctx = try semaContext(from: """
            package probe
            fun <T : Any> \(receiver).toString(): Int = 42
            fun <T : Any> \(receiver).hashCode(): String = "local"
            fun a(value: \(receiver == "T" ? "String" : "List<Int>")?): String = value.toString()
            fun b(value: \(receiver == "T" ? "String" : "List<String>")?): Int = value.hashCode()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        for (name, result) in [("toString", sema.types.stringType), ("hashCode", sema.types.intType)] {
            let call = try #require(memberCallExprIDs(named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner).first)
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.exprType(for: call) == result)
        }
    }

    @Test func safeCallKeepsMemberBeforeBareGenericExtension() throws {
        let ctx = try semaContext(from: """
            package probe
            fun <T> T.toString(): Int = 42
            fun <T> T.hashCode(): String = "local"
            fun a(value: String?): String? = value?.toString()
            fun b(value: String?): Int? = value?.hashCode()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .safeMemberCall(_, name, _, _, _) = expression else { continue }
            let call = ExprID(rawValue: Int32(index))
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(selected)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Any", ctx.interner.resolve(name)])
            count += 1
        }
        #expect(count == 2)
    }
}
