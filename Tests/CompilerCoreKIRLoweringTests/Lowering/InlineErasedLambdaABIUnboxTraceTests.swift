#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineErasedLambdaABIUnboxTraceTests {
    @Test(arguments: [false, true])
    func normalizesOnlyArgumentsWithoutAMatchingUnboxTrace(nullable: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "UnboxedInlineArgument", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let boxed = arena.appendTemporary(type: types.nullableAnyType)
        let producer = arena.appendTemporary()
        let signedAlias = KIRExprID(rawValue: .min)
        let copy = arena.appendTemporary()
        let typedErased = arena.appendTemporary(type: types.nullableAnyType)
        let overwritten = arena.appendTemporary()
        let cycle = arena.appendTemporary()
        let cyclePeer = arena.appendTemporary()
        let selfCopy = arena.appendTemporary()
        let missing = arena.appendTemporary()
        let missingCopy = arena.appendTemporary()
        let arguments = [copy, typedErased, overwritten, cycle, selfCopy, missingCopy]
        let parameterType = nullable ? types.makeNullable(types.charType) : types.charType
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("callback"),
            params: arguments.indices.map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(101 + $0)), type: parameterType)
            },
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        let unboxChar = interner.intern("kk_unbox_char")
        let staticUnboxChar = interner.intern("kk_unbox_char_static")
        let wrongUnbox = interner.intern("kk_unbox_int")
        var body: KIRLoweringEmitContext = [
            .call(callee: unboxChar, arguments: [boxed], result: producer, canThrow: false),
            .call(callee: wrongUnbox, arguments: [boxed], result: copy, canThrow: false),
            .copy(from: signedAlias, to: copy),
            .copy(from: producer, to: signedAlias),
            .copy(from: signedAlias, to: typedErased),
            .call(callee: staticUnboxChar, arguments: [boxed], result: overwritten, canThrow: false),
            .call(callee: wrongUnbox, arguments: [boxed], result: overwritten, canThrow: false),
            .call(callee: staticUnboxChar, arguments: [boxed], result: cycle, canThrow: false),
            .copy(from: cyclePeer, to: cycle),
            .copy(from: cycle, to: cyclePeer),
            .copy(from: selfCopy, to: selfCopy),
            .copy(from: missing, to: missingCopy),
            .call(callee: wrongUnbox, arguments: [boxed], result: nil, canThrow: false),
        ]
        let originalCount = body.count

        let normalized = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: arguments, lambdaFunction: lambda, module: module, ctx: ctx,
            erasedCallConvention: true, into: &body
        )

        #expect(normalized[1] == typedErased)
        try #require(body.count == originalCount + arguments.count - 1)
        #expect(body[originalCount] == .copy(from: copy, to: normalized[0]))
        #expect(arena.exprType(normalized[0]) == parameterType)
        for index in arguments.indices.dropFirst(2) {
            #expect(body[originalCount + index - 1] == .call(
                callee: unboxChar, arguments: [arguments[index]], result: normalized[index], canThrow: false
            ))
            #expect(arena.exprType(normalized[index]) == parameterType)
        }
    }

    @Test(arguments: [PrimitiveType.long, .ulong, .double])
    func sentinelCollidingNullableArgumentsKeepBoxOrSentinelForm(primitive: PrimitiveType) {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "UnboxedInlineArgument", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let boxed = arena.appendTemporary(type: types.nullableAnyType)
        let erased = arena.appendTemporary()
        let parameterType = types.make(.primitive(primitive, .nullable))
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("callback"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 101), type: parameterType)],
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        var body: KIRLoweringEmitContext = [
            .call(
                callee: ABILoweringPass.primitiveUnboxingCallee(for: primitive, interner: interner),
                arguments: [boxed], result: erased, canThrow: false
            ),
        ]

        let normalized = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: [erased], lambdaFunction: lambda, module: module, ctx: ctx,
            erasedCallConvention: true, into: &body
        )

        #expect(arena.exprType(normalized[0]) == parameterType)
        #expect(body.last == .call(
            callee: ABILoweringPass.primitiveBoxingCallee(for: primitive, interner: interner),
            arguments: [erased], result: normalized[0], canThrow: false
        ))
    }
}
#endif
