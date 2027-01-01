@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite(.serialized)
struct CInteropLongPointerTokenTests {
    @Test(arguments: [false, true])
    func longToPointerUsesConcreteRuntimeToken(aliased: Bool) throws {
        let spelling = aliased ? "pointerFromBits" : "toCPointer"
        let imported = aliased ? "toCPointer as pointerFromBits" : "toCPointer"
        let path = "/virtual/long-pointer-token.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            import kotlinx.cinterop.\(imported)
            fun word(raw: Long): CPointer<IntVar>? = raw.\(spelling)<IntVar>()
            fun wide(raw: Long): CPointer<LongVar>? = raw.\(spelling)()
            fun zero(): CPointer<IntVar>? = 0L.\(spelling)<IntVar>()
            public inline fun <reified T : CPointed> forwarded(raw: Long): CPointer<T>? = raw.\(spelling)<T>()
            fun safe(raw: Long?): CPointer<IntVar>? = raw?.\(spelling)<IntVar>()
            fun Long.implicit(): CPointer<IntVar>? = \(spelling)<IntVar>()
            public inline fun <reified T : CPointed> deferred(raw: Long): () -> CPointer<T>? = { raw.\(spelling)<T>() }
            """.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let fqName = ["kotlinx", "cinterop", "toCPointer"].map(ctx.interner.intern)
        let linked = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.externalLinkName(for: $0) == "kk_long_to_cpointer"
        }
        try #require(linked.count == 1)
        let id = try #require(linked.first)
        let signature = try #require(sema.symbols.functionSignature(for: id))
        #expect(signature.receiverType == sema.types.longType)
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.typeParameterSymbols.count == 1)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let binder = try #require(signature.typeParameterSymbols.first)
        let resultElement = sema.types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(resultElement)], nullability: .nullable))))
        for (name, elementName) in [("word", "IntVar"), ("wide", "LongVar"), ("zero", "IntVar"), ("forwarded", ""), ("safe", "IntVar"), ("implicit", "IntVar")] {
            let fn = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == name })
            let calls = fn.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == "kk_long_to_cpointer" else { return nil }
                #expect(!canThrow)
                return args
            }
            let args = try #require(calls.first)
            #expect(calls.count == 1)
            #expect(args.count == 2, "\(name) must pass value plus the concrete pointee token, not a padded or missing word")
            // Do not let the malformed count trap before reporting all cases.
            if args.count == 2 && !elementName.isEmpty {
                let elementSymbol = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
                let element = sema.types.make(.classType(ClassType(classSymbol: elementSymbol,
                    args: [], nullability: .nonNull)))
                let token = RuntimeTypeCheckToken.encode(type: element, sema: sema, interner: ctx.interner)
                #expect(fn.body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                    return result == args[1] && value == token
                })
            } else if args.count == 2 && name == "forwarded" {
                let caller = try #require(sema.symbols.functionSignature(for: fn.symbol))
                let parameter = try #require(caller.typeParameterSymbols.first)
                let witness = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter)
                #expect(fn.params.contains { $0.symbol == witness })
                #expect(kir.arena.expr(args[1]) == .symbolRef(witness))
            }
        }
        let deferredCalls = findAllKIRFunctions(in: kir).filter { fn in
            !["word", "wide", "zero", "forwarded", "safe", "implicit"].contains(ctx.interner.resolve(fn.name))
        }.flatMap { fn in
            fn.body.compactMap { instruction -> (KIRFunction, [KIRExprID])? in
                guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                return link == "kk_long_to_cpointer" ? (fn, args) : nil
            }
        }
        #expect(!deferredCalls.isEmpty)
        let outer = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == "deferred" })
        let outerSig = try #require(sema.symbols.functionSignature(for: outer.symbol))
        let outerBinder = try #require(outerSig.typeParameterSymbols.first)
        let classWitness = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: outerBinder)
        let componentWitness = SyntheticSymbolScheme.reifiedKTypeSymbol(for: outerBinder)
        #expect(outer.params.contains { $0.symbol == classWitness })
        #expect(outer.params.contains { $0.symbol == componentWitness })
        let pair = try #require(outer.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, args, result, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "__kk_pair_new", args.count == 2,
                  kir.arena.expr(args[0]) == .symbolRef(classWitness),
                  kir.arena.expr(args[1]) == .symbolRef(componentWitness)
            else { return nil }
            return result
        }.first)
        // The captured pair is actually inserted into the callable environment.
        #expect(outer.body.contains { instruction in
            guard case let .call(_, callee, args, _, _, _, _, _) = instruction else { return false }
            return ctx.interner.resolve(callee) == "kk_array_set" && args.count == 3 && args[2] == pair
        })
        for (fn, args) in deferredCalls {
            try #require(args.count == 2)
            // The generated lambda unpacks the exact class-token component
            // from its captured formal pair, never a synthesized zero token.
            let capturedPair = try #require(fn.body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, pairArgs, result, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_pair_first", result == args[1], pairArgs.count == 1
                else { return nil }
                return pairArgs[0]
            }.first)
            guard case let .symbolRef(witness)? = kir.arena.expr(capturedPair) else {
                Issue.record("Deferred conversion must unpack its captured formal witness pair")
                continue
            }
            #expect(fn.params.contains { $0.symbol == witness })
        }
    }

    // The official API is not reified. Preserve ordinary semantic acceptance,
    // but do not generate executable output for an erased caller without any
    // witness. An independent erased representation is still required.
    @Test
    func nonReifiedGenericCallerDiagnosesMissingWitness() throws {
        let path = "/virtual/long-pointer-erased-caller.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.toCPointer
            fun <T : CPointed> erased(raw: Long): CPointer<T>? = raw.toCPointer<T>()
            """.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-KIR-RESULT-TOKEN" })
    }

    @Test
    func ordinaryNonReifiedGenericsRemainAllowed() throws {
        let path = "/virtual/long-pointer-generic-control.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointed
            import kotlinx.cinterop.CPointer
            fun <T : CPointed> identity(pointer: CPointer<T>?): CPointer<T>? = pointer
            fun <T> identity(value: T): T = value
            """.utf8))
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitResultRoleIsNotAPropertyOrGeneralTypeToken() throws {
        let function = try #require(RuntimeABISpec.byName["kk_long_to_cpointer"])
        let property = try #require(RuntimeABISpec.byName["kk_cvar_cpointer_load"])
        #expect(function.functionResultTypeToken != nil)
        #expect(function.propertyGetterResultTypeToken == nil)
        #expect(property.functionResultTypeToken == nil)
        #expect(property.propertyGetterResultTypeToken?.setterLinkName == "kk_cvar_cpointer_store")
        let conversion = try #require(RuntimeABISpec.byName["kk_cpointer_reinterpret"])
        #expect(conversion.functionResultTypeToken?.operand == .handle)
        #expect(function.functionResultTypeToken?.operand == .value)
        #expect(Set(RuntimeABISpec.allFunctions.filter { $0.functionResultTypeToken != nil }.map(\.name)) == [function.name, conversion.name])
        #expect(RuntimeABISpec.allFunctions.filter { $0.propertyGetterResultTypeToken != nil }.map(\.name) == [property.name])
        #expect(RuntimeABISpec.byName["kk_op_safe_cast"]?.functionResultTypeToken == nil)
        let renamed = RuntimeABIFunctionSpec(name: "arbitrary", parameters: function.parameters,
            returnType: .intptr, section: "test", isThrowing: false)
        #expect(renamed.functionResultTypeToken == function.functionResultTypeToken)
        let wrong = RuntimeABIFunctionSpec(name: "arbitrary", parameters: Array(function.parameters.reversed()),
            returnType: .intptr, section: "test", isThrowing: false)
        #expect(wrong.functionResultTypeToken == nil)
    }

    @Test
    func typedCallableReferenceRetainsPointerResultWitness() throws {
        let path = "/virtual/long-pointer-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            import kotlinx.cinterop.toCPointer
            fun unbound(): (Long) -> CPointer<IntVar>? = Long::toCPointer
            fun bound(raw: Long): () -> CPointer<LongVar>? = raw::toCPointer
            """.utf8))
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        let allCalls = functions.flatMap { fn in
            fn.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                return link == "kk_long_to_cpointer" ? args : nil
            }
        }
        #expect(allCalls.count == 2)
        #expect(allCalls.allSatisfy { $0.count == 2 })
        for (name, elementName) in [("unbound", "IntVar"), ("bound", "LongVar")] {
            let creation = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let element = try #require(ctx.symbol("kotlinx.cinterop.\(elementName)"))
            let type = sema.types.make(.classType(ClassType(classSymbol: element, args: [], nullability: .nonNull)))
            let expected = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner)
            let token = try #require(creation.body.compactMap { instruction -> KIRExprID? in
                guard case let .constValue(result, .intLiteral(value)) = instruction, value == expected else { return nil }
                return result
            }.first)
            #expect(creation.body.contains { instruction in
                guard case let .call(_, callee, args, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == "kk_array_set" && args.count == 3 && args[2] == token
            })
        }
        for fn in functions {
            for instruction in fn.body {
                guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction,
                      (symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)) == "kk_long_to_cpointer"
                else { continue }
                try #require(args.count == 2)
                guard case let .symbolRef(witness)? = kir.arena.expr(args[1]) else {
                    Issue.record("Reference thunk must forward a captured token parameter")
                    continue
                }
                #expect(fn.params.contains { $0.symbol == witness })
            }
        }
    }

}
