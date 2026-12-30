@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NativePlacementAllocResolutionTests {
    @Test
    func barePlacementAllocBindersKeepFlagsBoundsAndOrder() throws {
        let ctx = try semaContext(from: "fun probe(): Int = 1", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let variable = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("CVariable")]))
        let bound = try #require(sema.symbols.propertyType(for: variable))
        var previous: SymbolID?
        for path in [["alloc", "T"], ["allocArray", "T"], ["allocArray", "$intLength", "T"]] {
            let binder = try #require(sema.symbols.lookup(fqName: pkg + ["NativePlacement"].map(ctx.interner.intern) + path.map(ctx.interner.intern)))
            let info = try #require(sema.symbols.symbol(binder))
            #expect(info.kind == .typeParameter && info.visibility == .private)
            #expect(info.flags.contains([.synthetic, .reifiedTypeParameter]))
            #expect(sema.symbols.typeParameterUpperBounds(for: binder) == [bound])
            if let previous { #expect(previous.rawValue < binder.rawValue) }
            previous = binder
            let parent = try #require(sema.symbols.parentSymbol(for: binder))
            let sig = try #require(sema.symbols.functionSignature(for: parent))
            #expect(sig.typeParameterSymbols == [binder])
            #expect(sig.typeParameterUpperBoundsList == [[bound]])
            #expect(sig.reifiedTypeParameterIndices == [0])
        }
    }

    @Test
    func allocUsesDeclaredPlacementMemberAndReifiedTypeArgument() throws {
        let context = try semaContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun allocate(scope: NativePlacement): IntVar = scope.alloc<IntVar>()
        fun allocateInherited(scope: MemScope): IntVar = scope.alloc<IntVar>()
        fun allocateNullable(scope: NativePlacement?): IntVar? = scope?.alloc<IntVar>()
        """)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let interner = context.interner
        let qualifiedPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let placement = try #require(sema.symbols.lookupNominal(
            fqName: qualifiedPackage + [interner.intern("NativePlacement")]
        ))
        let intVar = try #require(sema.symbols.lookupNominal(
            fqName: qualifiedPackage + [interner.intern("IntVar")]
        ))
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == interner.intern("alloc")
            default:
                return false
            }
        }
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == placement)
            #expect(binding.parameterMapping.isEmpty)
            #expect(binding.substitutedTypeArguments.count == 1)
            let argument = try #require(binding.substitutedTypeArguments.first)
            if case let .classType(type) = sema.types.kind(of: argument) {
                #expect(type.classSymbol == intVar)
            } else {
                Issue.record("Expected the explicit reified IntVar type argument")
            }
        }

        let nativePtr = try #require(sema.symbols.lookupNominal(
            fqName: qualifiedPackage + [interner.intern("NativePtr")]
        ))
        let nativePtrType = try #require(sema.symbols.propertyType(for: nativePtr))
        let rawNominals: [(String, TypeID)] = [
            ("CFunction", sema.types.anyType),
            ("BooleanVarOf", sema.types.booleanType),
            ("ByteVarOf", sema.types.byteType),
        ]
        for (name, bound) in rawNominals {
            let ownerFQName = qualifiedPackage + [interner.intern(name)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
            let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
            #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [bound])
            let constructor = try #require(sema.symbols.lookupAll(
                fqName: ownerFQName + [interner.intern("<init>")]
            ).first { symbol in
                sema.symbols.symbol(symbol)?.kind == .constructor
                    && sema.symbols.functionSignature(for: symbol)?.parameterTypes == [nativePtrType]
            })
            #expect(sema.symbols.parentSymbol(for: constructor) == owner)
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            let parameterType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            #expect(sema.types.kind(of: signature.returnType) == .classType(ClassType(
                classSymbol: owner, args: [.invariant(parameterType)], nullability: .nonNull
            )))
        }
    }

    @Test
    func allocRejectsTypeOutsideTheDeclaredUpperBound() throws {
        _ = try semaContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun bad(scope: NativePlacement) = scope.alloc<String>()
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func invalidMemberCannotFallBackToPrivatePackageExtension() throws {
        _ = try semaContext(from: ["""
        package kotlinx.cinterop
        private fun <T> NativePlacement.alloc(): T? = null
        """, """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        package consumer
        import kotlinx.cinterop.NativePlacement

        fun invalid(scope: NativePlacement) = scope.alloc<String>()
        """], expecting: [.error(atLeast: true)])
    }

}

@Suite
struct CInteropUsePinnedResolutionTests {
    @Test(arguments: [false, true])
    func pinnedNominalBinderKeepsExistingIdentityAndFlags(seed: Bool) throws {
        let phase = DataFlowSemaPhase()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: interner)
        let pinned = phase.ensureClassSymbol(named: "Pinned", in: pkg, symbols: symbols, interner: interner)
        let fqName = pkg + ["Pinned", "T"].map(interner.intern)
        let existing: SymbolID? = seed ? symbols.define(
            kind: .typeParameter, name: interner.intern("T"), fqName: fqName,
            declSite: nil, visibility: .private, flags: [.synthetic]
        ) : nil
        phase.registerCInteropPinnedStubs(
            cinteropPkg: pkg, pinnedSymbol: pinned, symbols: symbols, types: types, interner: interner
        )
        let binder = try #require(symbols.lookup(fqName: fqName))
        if let existing { #expect(binder == existing) }
        #expect(symbols.symbol(binder)?.flags == (seed ? [.synthetic] : []))
        #expect(symbols.typeParameterUpperBounds(for: binder) == [types.anyType])
        #expect(types.nominalTypeParameterSymbols(for: pinned) == [binder])
        phase.registerCInteropPinnedStubs(
            cinteropPkg: pkg, pinnedSymbol: pinned, symbols: symbols, types: types, interner: interner
        )
        #expect(symbols.lookup(fqName: fqName) == binder)
        #expect(symbols.symbol(binder)?.flags == (seed ? [.synthetic] : []))
    }

    @Test
    func bareScopeExtensionRegistrationPreservesOwnedBindersAndSignatureShapes() throws {
        let ctx = try semaContext(from: "fun probe(): Int = 1")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let types = sema.types
        let interner = ctx.interner
        let pkg = ["kotlinx", "cinterop"].map(interner.intern)
        let pinned = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern("Pinned")]))
        let cValue = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern("CValue")]))
        let cStructVar = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern("CStructVar")]))
        var binders = Set<SymbolID>()
        for name in ["usePinned", "useContents"] {
            let fqName = pkg + [interner.intern(name)]
            let function = try #require(symbols.lookup(fqName: fqName))
            let info = try #require(symbols.symbol(function))
            let signature = try #require(symbols.functionSignature(for: function))
            #expect(info.kind == .function)
            #expect(info.visibility == .public)
            #expect(info.flags.contains([.synthetic, .inlineFunction, .requiresLexicalExtensionScope]))
            let package = try #require(symbols.parentSymbol(for: function))
            #expect(symbols.symbol(package)?.fqName == pkg)
            try #require(signature.typeParameterSymbols.count == 2)
            try #require(signature.valueParameterSymbols.count == 1)
            let t = signature.typeParameterSymbols[0]
            let r = signature.typeParameterSymbols[1]
            let block = signature.valueParameterSymbols[0]
            for (index, child) in [t, r, block].enumerated() {
                #expect(symbols.parentSymbol(for: child) == function)
                #expect(symbols.symbol(child)?.visibility == .private)
                #expect(symbols.symbol(child)?.fqName == fqName + [interner.intern(["T", "R", "block"][index])])
                #expect(binders.insert(child).inserted)
            }
            #expect(t.rawValue + 1 == r.rawValue)
            #expect(r.rawValue + 1 == block.rawValue)
            #expect(block.rawValue + 1 == function.rawValue)
            #expect(symbols.symbol(t)?.kind == .typeParameter)
            #expect(symbols.symbol(r)?.kind == .typeParameter)
            #expect(symbols.symbol(block)?.kind == .valueParameter)
            #expect(symbols.symbol(block)?.flags.contains(.synthetic) == true)
            let tType = types.make(.typeParam(TypeParamType(symbol: t, nullability: .nonNull)))
            let rType = types.make(.typeParam(TypeParamType(symbol: r, nullability: .nonNull)))
            let upperBound = name == "usePinned" ? types.anyType : types.make(.classType(ClassType(
                classSymbol: cStructVar, args: [], nullability: .nonNull
            )))
            #expect(symbols.typeParameterUpperBounds(for: t) == [upperBound])
            #expect(signature.typeParameterUpperBoundsList == [[upperBound], []])
            #expect(signature.returnType == rType)
            #expect(signature.valueParameterHasDefaultValues == [false])
            #expect(signature.valueParameterIsVararg == [false])
            #expect(!signature.isSuspend)
            #expect(signature.classTypeParameterCount == 0)
            if name == "usePinned" {
                let pinnedType = types.make(.classType(ClassType(
                    classSymbol: pinned, args: [.invariant(tType)], nullability: .nonNull
                )))
                #expect(signature.receiverType == tType)
                #expect(signature.parameterTypes == [types.make(.functionType(FunctionType(
                    params: [pinnedType], returnType: rType, isSuspend: false, nullability: .nonNull
                )))])
            } else {
                let receiver = types.make(.classType(ClassType(
                    classSymbol: cValue, args: [.invariant(tType)], nullability: .nonNull
                )))
                #expect(signature.receiverType == receiver)
                #expect(signature.parameterTypes == [types.make(.functionType(FunctionType(
                    receiver: tType, params: [], returnType: rType, isSuspend: false, nullability: .nonNull
                )))])
            }
        }
    }

    @Test(arguments: ["usePinned", "withPinned", "*"])
    func importedUsePinnedKeepsInlineScopeBinding(mode: String) throws {
        let importLine = switch mode {
        case "withPinned": "import kotlinx.cinterop.usePinned as withPinned"
        case "*": "import kotlinx.cinterop.*"
        default: "import kotlinx.cinterop.usePinned"
        }
        let name = mode == "withPinned" ? mode : "usePinned"
        let ctx = try kirContext(from: """
        \(importLine)

        fun first(value: ByteArray): Byte {
            value.\(name)(block = { return value[0] })
        }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern(name)
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUsePinned)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) == true)
    }

    @Test
    func usePinnedRequiresVisibleImport() throws {
        _ = try semaContext(from: """
        fun missing(value: ByteArray): Int = value.usePinned { 1 }
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func usePinnedRejectsWrongArgumentLabel() throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.usePinned

        fun bad(value: ByteArray): Int = value.usePinned(wrong = { 1 })
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func sameNameExtensionUsesOrdinaryResolution() throws {
        let ctx = try semaContext(from: """
        private fun ByteArray.usePinned(work: () -> String): String = work()
        fun local(value: ByteArray): String = value.usePinned(work = { "local" })
        """)
        let sema = try #require(ctx.sema)
        let ordinary = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("usePinned")]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == ordinary })
    }

    @Test
    func safeCallKeepsNullableResultAndInlineScope() throws {
        let ctx = try kirContext(from: """
        import kotlinx.cinterop.usePinned

        fun first(value: ByteArray?): Int? = value?.usePinned { 1 }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .safeMemberCall(_, callee, _, _, _) = expression {
                return callee == ctx.interner.intern("usePinned")
            }
            return false
        }.first)
        #expect(sema.bindings.scopeFunctionKind(for: call) == .scopeUsePinned)
        #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(sema.types.intType))
        guard case let .safeMemberCall(_, _, _, args, _) = ast.arena.expr(call) else {
            Issue.record("Expected safe member call")
            return
        }
        let argument = try #require(args.first)
        let argumentType = try #require(sema.bindings.exprType(for: argument.expr))
        guard case let .functionType(lambda) = sema.types.kind(of: argumentType) else {
            Issue.record("Expected a typed scope lambda")
            return
        }
        #expect(sema.types.makeNonNullable(lambda.returnType) == sema.types.intType)
        #expect(lambda.receiver == nil)
        #expect(lambda.params.count == 1)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments.count == 2)
        let resultArgument = try #require(binding.substitutedTypeArguments.last)
        #expect(sema.types.makeNonNullable(resultArgument) == sema.types.intType)
    }

}
