#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testInlineLoweringMapsReifiedTypeTokenSymbolRefToHiddenArgument() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()

        let packageName = interner.intern("demo")
        let mainName = interner.intern("main")
        let inlineName = interner.intern("inlineToken")
        let typeParameterName = interner.intern("T")
        let intType = types.make(.primitive(.int, .nonNull))

        let mainSymbol = symbols.define(
            kind: .function,
            name: mainName,
            fqName: [packageName, mainName],
            declSite: nil,
            visibility: .public
        )
        let inlineSymbol = symbols.define(
            kind: .function,
            name: inlineName,
            fqName: [packageName, inlineName],
            declSite: nil,
            visibility: .public,
            flags: [.inlineFunction]
        )
        let typeParameterSymbol = symbols.define(
            kind: .typeParameter,
            name: typeParameterName,
            fqName: [packageName, interner.intern("$inlineToken"), typeParameterName],
            declSite: nil,
            visibility: .private,
            flags: [.reifiedTypeParameter]
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: intType,
                typeParameterSymbols: [typeParameterSymbol],
                reifiedTypeParameterIndices: Set([0])
            ),
            for: inlineSymbol
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: intType
            ),
            for: mainSymbol
        )

        let hiddenTokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameterSymbol)
        let inlineTokenExpr = arena.appendExpr(.temporary(0), type: intType)
        let callerTokenExpr = arena.appendExpr(.intLiteral(321), type: intType)
        let callerResultExpr = arena.appendExpr(.temporary(1), type: intType)

        let inlineFunction = KIRFunction(
            symbol: inlineSymbol,
            name: inlineName,
            params: [KIRParameter(symbol: hiddenTokenSymbol, type: intType)],
            returnType: intType,
            body: [
                .constValue(result: inlineTokenExpr, value: .symbolRef(typeParameterSymbol)),
                .returnValue(inlineTokenExpr),
            ],
            isSuspend: false,
            isInline: true
        )
        let mainFunction = KIRFunction(
            symbol: mainSymbol,
            name: mainName,
            params: [],
            returnType: intType,
            body: [
                .constValue(result: callerTokenExpr, value: .intLiteral(321)),
                .call(
                    symbol: inlineSymbol,
                    callee: inlineName,
                    arguments: [callerTokenExpr],
                    result: callerResultExpr,
                    canThrow: false
                ),
                .returnValue(callerResultExpr),
            ],
            isSuspend: false,
            isInline: false
        )

        let mainDeclID = arena.appendDecl(.function(mainFunction))
        _ = arena.appendDecl(.function(inlineFunction))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainDeclID])],
            arena: arena
        )

        let ctx = try runLowering(module: module, interner: interner, moduleName: "InlineReifiedToken", sema: makeSemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics).ctx, diagnostics: diagnostics)

        let loweredMain = try requireTestValue(module.arena.decl(mainDeclID)?.function, "Expected lowered main function.")

        let loweredCallees = loweredMain.body.compactMap { instruction -> InternedString? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else {
                return nil
            }
            return callee
        }
        #expect(!loweredCallees.contains(inlineName))

        let symbolRefConstants = loweredMain.body.compactMap { instruction -> SymbolID? in
            guard case let .constValue(_, value) = instruction,
                  case let .symbolRef(symbol) = value
            else {
                return nil
            }
            return symbol
        }
        #expect(!symbolRefConstants.contains(typeParameterSymbol))

        let returnExpr = try #require(loweredMain.body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(value) = instruction else {
                return nil
            }
            return value
        }.first)
        #expect(returnExpr == callerResultExpr)

        let tokenSourceExpr: KIRExprID? = loweredMain.body.compactMap { instruction -> KIRExprID? in
            if case let .copy(from, to) = instruction, to == callerResultExpr {
                return from
            }
            if case let .call(_, callee, arguments, result, _, _, _, _) = instruction,
               (callee == ctx.interner.intern(RuntimeCall.unboxInt.name)
                   || callee == ctx.interner.intern(RuntimeCall.unboxIntStatic.name)),
               arguments == [callerTokenExpr],
               result == callerResultExpr
            {
                return callerTokenExpr
            }
            return nil
        }.first
        let sourceExpr = try #require(tokenSourceExpr, "expected hidden token value to flow into call result register")
        guard case let .intLiteral(returnedLiteral)? = module.arena.expr(sourceExpr) else {
            Issue.record("Expected inline result source to resolve to hidden token argument value.")
            return
        }
        #expect(returnedLiteral == 321)
    }
}

extension LoweringPassRegressionTests {

    // STDLIB-IO-FN-040: BufferedReader.useLines must inject closureRaw.
    //
    // CLEANUP-STUB-115 removed the parallel `kk_path_useLines`/`kk_path_useLines_default`
    // coverage this file used to carry (`kotlin.io.path.Path`'s synthetic stubs were
    // deleted entirely, so those callees no longer reach `rewriteFileCall`). This is the
    // BufferedReader branch of the same closureRaw-injection logic in
    // `CollectionLiteralLoweringPass+CallRewriteFile.swift`, which previously had no
    // Lowering-pass-level coverage of its own (only Runtime-level cdecl tests).
    @Test
    func testBufferedReaderUseLinesRewriteAddsClosureRawArgument() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let ctx = makeKIRContext(
            moduleName: "BufferedReaderUseLinesRewrite",
            interner: interner
        )

        let readerExpr = arena.appendExpr(.temporary(0))
        let lambdaExpr = arena.appendExpr(.temporary(1))
        let resultExpr = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern(RuntimeCall.bufferedReaderUseLines.name),
                    arguments: [readerExpr, lambdaExpr],
                    result: resultExpr,
                    canThrow: true
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        let lowered = try requireTestValue(module.arena.decl(declID)?.function, "expected lowered function")

        let useLinesCall = lowered.body.compactMap { instruction -> (arguments: [KIRExprID], canThrow: Bool)? in
            guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                  callee == interner.intern(RuntimeCall.bufferedReaderUseLines.name)
            else { return nil }
            return (arguments, canThrow)
        }.first

        guard let call = useLinesCall else {
            Issue.record("Expected __kk_buffered_reader_useLines call after collection literal lowering")
            return
        }
        #expect(call.arguments.count == 3, "useLines should receive receiverRaw, fnPtr, and closureRaw")
        #expect(call.canThrow)
    }

    // STDLIB-IO-FN-017: BufferedReader.forEachLine must inject closureRaw.
    @Test
    func testBufferedReaderForEachLineRewriteAddsClosureRawArgument() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let ctx = makeKIRContext(
            moduleName: "BufferedReaderForEachLineRewrite",
            interner: interner
        )

        let readerExpr = arena.appendExpr(.temporary(0))
        let actionExpr = arena.appendExpr(.temporary(1))
        let resultExpr = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(
                    callee: interner.intern(RuntimeCall.bufferedReaderForEachLine.name),
                    arguments: [readerExpr, actionExpr],
                    result: resultExpr,
                    canThrow: true
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        let lowered = try requireTestValue(module.arena.decl(declID)?.function, "expected lowered function")

        let forEachLineCall = lowered.body.compactMap { instruction -> (arguments: [KIRExprID], canThrow: Bool)? in
            guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                  callee == interner.intern(RuntimeCall.bufferedReaderForEachLine.name)
            else { return nil }
            return (arguments, canThrow)
        }.first

        guard let call = forEachLineCall else {
            Issue.record("Expected __kk_buffered_reader_forEachLine call after collection literal lowering")
            return
        }
        #expect(call.arguments.count == 3, "forEachLine should receive receiverRaw, fnPtr, and closureRaw")
        #expect(call.canThrow)
    }
}

extension LoweringPassRegressionTests {

    private func forEachLambda(
        in module: KIRModule,
        interner: StringInterner
    ) throws -> KIRFunction {
        let main = try findKIRFunction(named: "main", in: module, interner: interner)
        let lambdaSymbol = try #require(main.body.lazy.compactMap { instruction -> SymbolID? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == interner.intern("forEach"),
                  let lambdaExpr = arguments.last,
                  case let .symbolRef(symbol) = module.arena.expr(lambdaExpr)
            else { return nil }
            return symbol
        }.first)
        return try #require(findAllKIRFunctions(in: module).first { $0.symbol == lambdaSymbol })
    }

    private func enclosingLambdaParamExprs(
        in function: KIRFunction
    ) throws -> Set<KIRExprID> {
        let valueParam = try #require(function.params.last)
        var exprs = Set(function.body.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, value) = instruction,
                  case let .symbolRef(symbol) = value,
                  symbol == valueParam.symbol
            else { return nil }
            return result
        })
        var grew = true
        while grew {
            grew = false
            for case let .copy(from, to) in function.body where exprs.contains(from) && !exprs.contains(to) {
                exprs.insert(to)
                grew = true
            }
        }
        return try #require(exprs.isEmpty ? nil : exprs)
    }

    private func readExprIDs(in function: KIRFunction) -> [KIRExprID] {
        function.body.flatMap { instruction -> [KIRExprID] in
            switch instruction {
            case let .jumpIfEqual(lhs, rhs, _):
                return [lhs, rhs]
            case let .binary(_, lhs, rhs, _):
                return [lhs, rhs]
            case let .unary(_, operand, _):
                return [operand]
            case let .nullAssert(operand, _):
                return [operand]
            case let .call(_, _, arguments, _, _, _, _, _):
                return arguments
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                return [receiver] + arguments
            case let .jumpIfNotNull(value, _):
                return [value]
            case let .storeGlobal(value, _):
                return [value]
            case let .rethrow(value):
                return [value]
            case let .returnIfEqual(lhs, rhs):
                return [lhs, rhs]
            case let .returnValue(value):
                return [value]
            case let .nonLocalReturn(value, _):
                return value.map { [$0] } ?? []
            case let .beginNonLocalReturnScope(value, _, _):
                return [value]
            case let .resumeNonLocalReturn(value):
                return [value]
            case .beginBlock, .endBlock, .label, .jump, .constValue, .copy,
                 .loadGlobal, .returnUnit, .endNonLocalReturnScope, .nop,
                 .beginFinallyCleanup, .endFinallyCleanup,
                 .beginFinallyGuard, .endFinallyGuard:
                return []
            }
        }
    }

    @Test
    func nestedImplicitItInsideInlinedArrayInitReadsInnerIndex() throws {
        let source = """
        fun main() {
            listOf(1).forEach {
                println(ByteArray(4) { (it * 7).toByte() }.toList())
            }
        }
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let lambda = try forEachLambda(in: module, interner: ctx.interner)
        let callees = Set(extractCallees(from: lambda.body, interner: ctx.interner))
        #expect(callees.isSuperset(of: [RuntimeCall.arrayNewChecked.name, RuntimeCall.arraySet.name]))
        let outerParamExprs = try enclosingLambdaParamExprs(in: lambda)
        #expect(readExprIDs(in: lambda).allSatisfy { !outerParamExprs.contains($0) })
    }

    @Test
    func nestedImplicitItInsideInlinedRepeatReadsInnerIndex() throws {
        let source = """
        fun main() {
            listOf("x").forEach {
                repeat(3) { println(it) }
            }
        }
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let lambda = try forEachLambda(in: module, interner: ctx.interner)
        #expect(extractCallees(from: lambda.body, interner: ctx.interner).contains("println"))
        let outerParamExprs = try enclosingLambdaParamExprs(in: lambda)
        #expect(readExprIDs(in: lambda).allSatisfy { !outerParamExprs.contains($0) })
    }

    @Test
    func explicitInnerParamKeepsOuterImplicitItReachable() throws {
        let source = """
        fun main() {
            listOf(5).forEach {
                println(IntArray(3) { idx -> idx + it }.toList())
            }
        }
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let lambda = try forEachLambda(in: module, interner: ctx.interner)
        let callees = Set(extractCallees(from: lambda.body, interner: ctx.interner))
        #expect(callees.isSuperset(of: [RuntimeCall.arrayNewChecked.name, RuntimeCall.arraySet.name]))
        let outerParamExprs = try enclosingLambdaParamExprs(in: lambda)
        #expect(readExprIDs(in: lambda).contains { outerParamExprs.contains($0) })
    }
}
#endif
