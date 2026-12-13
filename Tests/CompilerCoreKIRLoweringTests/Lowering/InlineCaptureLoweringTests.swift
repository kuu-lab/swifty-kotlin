@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

struct InlineNestedCaptureTests {
    @Test(arguments: [1, 2], [false, true])
    func capturesRespectTheCallbackParameterABI(captureCount: Int, hasClosureParam: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(moduleName: "CaptureABI", interner: interner, sema: sema, diagnostics: diagnostics)
        let symbol = SymbolID(rawValue: 1)
        let callable = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let allCaptures = [arena.appendTemporary(type: types.intType), arena.appendTemporary(type: types.stringType)]
        let allValues = [arena.appendExpr(.intLiteral(7), type: types.intType), arena.appendExpr(.stringLiteral(interner.intern("message")), type: types.stringType)]
        let captures = Array(allCaptures.suffix(captureCount))
        let values = Array(allValues.suffix(captureCount))
        arena.registerLambdaCaptureArgs(symbol, captureArgs: captures)
        arena.callableValueInfoByExprID[callable] = KIRCallableValueInfo(
            symbol: symbol, callee: interner.intern("callback"), captureArguments: captures,
            hasClosureParam: hasClosureParam
        )
        var emitted = KIRLoweringEmitContext()
        let arguments = InlineLoweringPass().lambdaCaptureArguments(
            for: callable, symbol: symbol, aliases: Dictionary(uniqueKeysWithValues: zip(captures, values)),
            arena: arena, ctx: ctx, into: &emitted
        )
        let shouldPack = captureCount >= 2 && hasClosureParam
        if shouldPack {
            #expect(arguments.count == 1)
            let storedValues = emitted.instructions.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_array_set" else { return nil }
                return arguments.last
            }
            #expect(storedValues == values)
            let allocatedSlots = emitted.instructions.compactMap { instruction -> Int64? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_object_new",
                      let first = arguments.first,
                      case let .intLiteral(value)? = arena.expr(first) else { return nil }
                return value
            }
            let fieldOffsets = emitted.instructions.compactMap { instruction -> Int64? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_array_set",
                      arguments.count > 1,
                      case let .intLiteral(value)? = arena.expr(arguments[1]) else { return nil }
                return value
            }
            let expectedLayout = LeanClosureCapturePlanner.authoritativeDecision(
                captureCount: captureCount,
                captureIndex: 0
            )
            #expect(allocatedSlots == [expectedLayout.slotCount])
            #expect(fieldOffsets == (0 ..< captureCount).map {
                LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: $0
                ).fieldOffset
            })
        } else {
            #expect(arguments == values)
            #expect(emitted.instructions.isEmpty)
        }
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == captures)
    }

    @Test
    func expressionCaptureMapWinsForArgumentsAndClonedCaptures() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let callable = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let cloned = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let expressionCapture = arena.appendTemporary(type: types.stringType)
        let symbolCapture = arena.appendTemporary(type: types.stringType)
        let expressionValue = arena.appendExpr(.stringLiteral(interner.intern("expression")), type: types.stringType)
        let symbolValue = arena.appendExpr(.stringLiteral(interner.intern("symbol")), type: types.stringType)
        arena.registerLambdaCaptureArgs(symbol, captureArgs: [symbolCapture])
        let pass = InlineLoweringPass()
        pass.lambdaCaptureArgsByExpr[callable] = [expressionCapture]
        arena.callableValueInfoByExprID[callable] = KIRCallableValueInfo(
            symbol: symbol, callee: interner.intern("callback"), captureArguments: [expressionCapture],
            hasClosureParam: false
        )
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(moduleName: "CapturePriority", interner: interner, sema: sema, diagnostics: diagnostics)
        var emitted = KIRLoweringEmitContext()
        let arguments = pass.lambdaCaptureArguments(
            for: callable, symbol: symbol, aliases: [expressionCapture: expressionValue, symbolCapture: symbolValue],
            arena: arena, ctx: ctx, into: &emitted
        )
        #expect(arguments == [expressionValue])
        #expect(emitted.instructions.isEmpty)

        pass.recordClonedLambdaCaptures(
            source: callable, cloned: cloned, value: .symbolRef(symbol),
            aliases: [expressionCapture: expressionValue, symbolCapture: symbolValue], arena: arena
        )
        #expect(pass.lambdaCaptureArgsByExpr[cloned] == [expressionValue])
        let clonedInfo = try #require(arena.callableValueInfo(for: cloned))
        #expect(clonedInfo.captureArguments == [expressionValue])
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == [symbolCapture])
    }

    @Test(arguments: [false, true])
    func clonedCapturesRemainAvailableToCoroutineLowering(hasCallableInfo: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let name = interner.intern("capturedBlock")
        let source = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let capture = arena.appendTemporary(type: types.intType)
        let first = arena.appendExpr(.intLiteral(7), type: types.intType)
        let second = arena.appendExpr(.intLiteral(11), type: types.intType)
        let firstClone = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let secondClone = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        arena.registerLambdaCaptureArgs(symbol, captureArgs: [capture])
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: [], returnType: types.unitType,
            body: [.returnUnit], isSuspend: true, isInline: false
        )))
        if hasCallableInfo {
            arena.callableValueInfoByExprID[source] = KIRCallableValueInfo(
                symbol: symbol, callee: name, captureArguments: [capture], hasClosureParam: true
            )
        }
        let pass = InlineLoweringPass()
        pass.recordClonedLambdaCaptures(
            source: source, cloned: firstClone, value: .symbolRef(symbol),
            aliases: [capture: first], arena: arena
        )
        pass.recordClonedLambdaCaptures(
            source: source, cloned: secondClone, value: .symbolRef(symbol),
            aliases: [capture: second], arena: arena
        )
        let firstInfo = try #require(arena.callableValueInfo(for: firstClone))
        let secondInfo = try #require(arena.callableValueInfo(for: secondClone))
        #expect(firstInfo.captureArguments == [first])
        #expect(secondInfo.captureArguments == [second])
        #expect(firstInfo.hasClosureParam == hasCallableInfo)
        #expect(secondInfo.hasClosureParam == hasCallableInfo)
        #expect(arena.lambdaCaptureArgsBySymbol[symbol] == [capture])
    }

    @Test(arguments: [false, true], [false, true])
    func lambdaReturnsCallerArgument(captured: Bool, bodylessSnapshot: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let lambdaSymbol = SymbolID(rawValue: 1)
        let visitSymbol = SymbolID(rawValue: 2)
        let captureParam = SymbolID(rawValue: 11)
        let lambdaParam = SymbolID(rawValue: 12)
        let valueParam = SymbolID(rawValue: 13)
        let actionParam = SymbolID(rawValue: 14)
        func ref(_ symbol: SymbolID) -> KIRExprID {
            arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        func function(
            _ symbol: SymbolID, _ name: String, _ params: [SymbolID],
            _ body: [KIRInstruction], inline: Bool = false, bodyless: Bool = false
        ) -> KIRFunction {
            KIRFunction(
                symbol: symbol, name: interner.intern(name),
                params: params.map { KIRParameter(symbol: $0, type: types.intType) },
                returnType: types.intType, body: body, isSuspend: false,
                isInline: inline, isInlineOnly: bodyless
            )
        }
        let returnedParam = captured ? captureParam : lambdaParam
        let returnedValue = ref(returnedParam)
        let lambda = function(lambdaSymbol, "lambda", captured ? [captureParam, lambdaParam] : [lambdaParam], [
            .constValue(result: returnedValue, value: .symbolRef(returnedParam)),
            .returnValue(returnedValue),
        ])
        let value = ref(valueParam)
        let action = ref(actionParam)
        let visitResult = arena.appendTemporary(type: types.intType)
        let visit = function(visitSymbol, "visit", [valueParam, actionParam], [
            .constValue(result: value, value: .symbolRef(valueParam)),
            .constValue(result: action, value: .symbolRef(actionParam)),
            .call(callee: LoweringTestRuntime.callee("function_invoke", interner: interner),
                  arguments: [action, value], result: visitResult, canThrow: false),
            .returnValue(visitResult),
        ], inline: true, bodyless: bodylessSnapshot)
        let seven = arena.appendExpr(.intLiteral(7), type: types.intType)
        let eleven = arena.appendExpr(.intLiteral(11), type: types.intType)
        if captured { arena.registerLambdaCaptureArgs(lambdaSymbol, captureArgs: [seven]) }
        let lambdaRef = ref(lambdaSymbol)
        let result = arena.appendTemporary(type: types.intType)
        let caller = function(SymbolID(rawValue: 3), "caller", [], [
            .constValue(result: seven, value: .intLiteral(7)),
            .constValue(result: eleven, value: .intLiteral(11)),
            .constValue(result: lambdaRef, value: .symbolRef(lambdaSymbol)),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [eleven, lambdaRef],
                  result: result, canThrow: false),
            .returnValue(result),
        ])
        let callerID = arena.appendDecl(.function(caller))
        for fn in [visit, lambda] { _ = arena.appendDecl(.function(fn)) }
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))
        #expect(!context.diagnostics.hasError)
        let lowered = try #require(arena.decl(callerID)?.function)
        let copies = lowered.body.compactMap { instruction -> KIRExprID? in
            guard case let .copy(from, _) = instruction else { return nil }
            return from
        }
        #expect(copies.contains(captured ? seven : eleven))
        #expect(!lowered.body.contains { if case .constValue(_, .unit) = $0 { true } else { false } })
    }

    @Test(arguments: [false, true], [false, true])
    func nestedCapturesUseCallerSlots(nonLocalReturn: Bool, bodylessSnapshot: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let outerSymbol = SymbolID(rawValue: 1)
        let innerSymbol = SymbolID(rawValue: 2)
        let visitSymbol = SymbolID(rawValue: 3)
        let offsetSymbol = SymbolID(rawValue: 4)
        let outerParam = SymbolID(rawValue: 11)
        let captureParam = SymbolID(rawValue: 12)
        let offsetParam = SymbolID(rawValue: 13)
        let valueParam = SymbolID(rawValue: 14)
        let actionParam = SymbolID(rawValue: 15)
        let blockParam = SymbolID(rawValue: 16)
        func ref(_ symbol: SymbolID) -> KIRExprID {
            arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        func invoke(_ args: [KIRExprID], result: KIRExprID) -> KIRInstruction {
            .call(callee: LoweringTestRuntime.callee("function_invoke", interner: interner),
                  arguments: args, result: result, canThrow: false)
        }
        func function(
            _ symbol: SymbolID, _ name: String, _ params: [SymbolID],
            _ body: [KIRInstruction], inline: Bool = false, bodyless: Bool = false
        ) -> KIRFunction {
            KIRFunction(
                symbol: symbol, name: interner.intern(name),
                params: params.map { KIRParameter(symbol: $0, type: types.intType) },
                returnType: types.intType, body: body, isSuspend: false,
                isInline: inline, isInlineOnly: bodyless
            )
        }

        let outerValue = ref(outerParam)
        let capture = ref(captureParam)
        let offset = ref(offsetParam)
        let sum = arena.appendTemporary(type: types.intType)
        let innerRef = ref(innerSymbol)
        arena.registerLambdaCaptureArgs(innerSymbol, captureArgs: [outerValue])
        let inner = function(innerSymbol, "inner", [captureParam, offsetParam], [
            .constValue(result: capture, value: .symbolRef(captureParam)),
            .constValue(result: offset, value: .symbolRef(offsetParam)),
            .binary(op: .add, lhs: capture, rhs: offset, result: sum),
            nonLocalReturn ? .nonLocalReturn(sum) : .returnValue(sum),
        ])

        let block = ref(blockParam)
        let three = arena.appendExpr(.intLiteral(3), type: types.intType)
        let offsetResult = arena.appendTemporary(type: types.intType)
        let withOffset = function(offsetSymbol, "withOffset", [blockParam], [
            .constValue(result: block, value: .symbolRef(blockParam)),
            .constValue(result: three, value: .intLiteral(3)),
            invoke([block, three], result: offsetResult),
            .returnValue(offsetResult),
        ], inline: true, bodyless: bodylessSnapshot)
        let outerResult = arena.appendTemporary(type: types.intType)
        let outer = function(outerSymbol, "outer", [outerParam], [
            .constValue(result: outerValue, value: .symbolRef(outerParam)),
            .constValue(result: innerRef, value: .symbolRef(innerSymbol)),
            .call(symbol: offsetSymbol, callee: withOffset.name, arguments: [innerRef],
                  result: outerResult, canThrow: false),
            .returnValue(outerResult),
        ])

        let value = ref(valueParam)
        let action = ref(actionParam)
        let visitResult = arena.appendTemporary(type: types.intType)
        let visit = function(visitSymbol, "visit", [valueParam, actionParam], [
            .constValue(result: value, value: .symbolRef(valueParam)),
            .constValue(result: action, value: .symbolRef(actionParam)),
            invoke([action, value], result: visitResult),
            .returnValue(visitResult),
        ], inline: true)

        let outerRef = ref(outerSymbol)
        let seven = arena.appendExpr(.intLiteral(7), type: types.intType)
        let eleven = arena.appendExpr(.intLiteral(11), type: types.intType)
        let firstResult = arena.appendTemporary(type: types.intType)
        let secondResult = arena.appendTemporary(type: types.intType)
        let caller = function(SymbolID(rawValue: 5), "caller", [], [
            .constValue(result: seven, value: .intLiteral(7)),
            .constValue(result: eleven, value: .intLiteral(11)),
            .constValue(result: outerRef, value: .symbolRef(outerSymbol)),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [seven, outerRef],
                  result: firstResult, canThrow: false),
            .call(symbol: visitSymbol, callee: visit.name, arguments: [eleven, outerRef],
                  result: secondResult, canThrow: false),
            .returnValue(secondResult),
        ])
        let callerID = arena.appendDecl(.function(caller))
        for fn in [visit, withOffset, outer, inner] { _ = arena.appendDecl(.function(fn)) }
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))
        #expect(!context.diagnostics.hasError)
        let lowered = try #require(arena.decl(callerID)?.function)
        let sums = lowered.body.compactMap { instruction -> (KIRExprID, KIRExprID)? in
            guard case let .binary(.add, lhs, rhs, _) = instruction else { return nil }
            return (lhs, rhs)
        }
        #expect(sums.map { $0.0 } == [seven, eleven])
        #expect(sums.allSatisfy { arena.expr($0.1) == .intLiteral(3) })
        #expect(arena.lambdaCaptureArgsBySymbol[innerSymbol] == [outerValue])
        #expect(!lowered.body.contains { if case .nonLocalReturn = $0 { true } else { false } })
        #expect(!lowered.body.contains { if case .call = $0 { true } else { false } })
    }
}

@Suite
struct NonInlineRecursiveCallbackTests {
    @Test
    func mandatoryTemplatesKeepTheirRecursionDiagnostics() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()
        let explicit = symbols.define(
            kind: .function, name: interner.intern("explicit"), fqName: [interner.intern("explicit")],
            declSite: nil, visibility: .public, flags: [.inlineFunction]
        )
        bindings.bindDecl(DeclID(rawValue: 0), symbol: explicit)
        let lambda = symbols.define(
            kind: .function, name: interner.intern("lambda"), fqName: [interner.intern("lambda")],
            declSite: nil, visibility: .private, flags: []
        )
        let arena = KIRArena()
        for symbol in [explicit, lambda] {
            let name = try #require(symbols.symbol(symbol)?.name)
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: name, params: [], returnType: types.unitType,
                body: [.call(symbol: symbol, callee: name, arguments: [], result: nil,
                             canThrow: false)],
                isSuspend: false, isInline: true, isInlineOnly: true
            )))
        }
        let sema = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let options = makeCompilationContext(inputs: [], moduleName: "Templates", includeStdlib: false).options
        let context = KIRContext(diagnostics: diagnostics, options: options, interner: interner, sema: sema)
        let module = KIRModule(files: [], arena: arena)
        try InlineLoweringPass().run(module: module, ctx: context)
        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-INL-0001" && $0.message.contains("recursive") })
        #expect(findAllKIRFunctions(in: module).allSatisfy { $0.isInlineOnly })
    }

    @Test
    func recursiveDeclarationsKeepNativeBodiesAndCalls() throws {
        let source = """
        fun process(value: Int, handler: (Int) -> Int): Int {
            return if (value == 0) handler(value) else process(value - 1, handler)
        }
        fun Int.extension(handler: (Int) -> Int): Int {
            return if (this == 0) handler(this) else (this - 1).extension(handler)
        }
        fun even(value: Int, handler: (Int) -> Int): Int =
            if (value == 0) handler(value) else odd(value - 1, handler)
        fun odd(value: Int, handler: (Int) -> Int): Int =
            if (value == 0) handler(value) else even(value - 1, handler)
        fun plain(value: Int, handler: (Int) -> Int): Int = handler(value)
        inline fun explicitInline(value: Int, handler: (Int) -> Int): Int = handler(value)
        fun wrapped(value: Int, handler: (Int) -> Int): Int =
            if (value == 0) handler(value) else step(value - 1, handler)
        inline fun step(value: Int, noinline handler: (Int) -> Int): Int = wrapped(value, handler)
        """
        let path = "/tmp/noninline-recursive-callback.kt"
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let module = try #require(context.kir)
        let recursiveNames: Set<String> = ["process", "extension", "even", "odd", "wrapped"]
        let before = findAllKIRFunctions(in: module).filter {
            recursiveNames.contains(context.interner.resolve($0.name))
        }
        #expect(before.count == 5)
        #expect(before.allSatisfy { $0.isInlineOnly })
        try LoweringPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let functions = findAllKIRFunctions(in: module)
        let recursive = functions.filter { recursiveNames.contains(context.interner.resolve($0.name)) }
        #expect(recursive.count == 5)
        #expect(recursive.allSatisfy { !$0.isInline && !$0.isInlineOnly })
        let symbols = Set(recursive.map(\.symbol))
        for function in recursive {
            #expect(function.body.contains {
                if case let .call(symbol?, _, _, _, _, _, _, _) = $0 { return symbols.contains(symbol) }
                return false
            })
        }
        let plain = try #require(functions.first { context.interner.resolve($0.name) == "plain" })
        #expect(plain.isInline && plain.isInlineOnly)
        let explicit = try #require(functions.first { context.interner.resolve($0.name) == "explicitInline" })
        #expect(explicit.isInline && !explicit.isInlineOnly)
    }
}

struct InlineTypeSubstitutionTests {
    @Test
    func substitutesNestedNullableGenericAndFunctionReceiverTypesForImportedInline() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()

        let package = interner.intern("inlineSubstitution")
        let inlineName = interner.intern("importedInline")
        let inlineSymbol = symbols.define(
            kind: .function,
            name: inlineName,
            fqName: [package, inlineName],
            declSite: nil,
            visibility: .public,
            flags: [.inlineFunction, .importedLibrary]
        )
        let typeParameterSymbols = ["T", "U", "V"].map { name in
            let internedName = interner.intern(name)
            return symbols.define(
                kind: .typeParameter,
                name: internedName,
                fqName: [package, inlineName, internedName],
                declSite: nil,
                visibility: .private
            )
        }
        let tType = types.make(.typeParam(TypeParamType(symbol: typeParameterSymbols[0])))
        let nullableTType = types.make(.typeParam(TypeParamType(
            symbol: typeParameterSymbols[0],
            nullability: .nullable
        )))
        let nullableUType = types.make(.typeParam(TypeParamType(
            symbol: typeParameterSymbols[1],
            nullability: .nullable
        )))
        let vType = types.make(.typeParam(TypeParamType(symbol: typeParameterSymbols[2])))

        let boxSymbol = symbols.define(
            kind: .class,
            name: interner.intern("Box"),
            fqName: [package, interner.intern("Box")],
            declSite: nil,
            visibility: .public
        )
        let expectedBoxType = types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(nullableTType)],
            nullability: .nullable
        )))
        let actualBoxType = types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(types.stringType)],
            nullability: .nullable
        )))

        let expectedFunctionType = types.make(.functionType(FunctionType(
            receiver: nullableUType,
            params: [vType],
            returnType: nullableUType,
            nullability: .nullable
        )))
        let actualFunctionType = types.make(.functionType(FunctionType(
            receiver: types.intType,
            params: [types.stringType],
            returnType: types.intType,
            nullability: .nullable
        )))

        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [expectedBoxType, expectedFunctionType],
                returnType: expectedFunctionType,
                typeParameterSymbols: typeParameterSymbols
            ),
            for: inlineSymbol
        )

        let boxArgument = arena.appendTemporary(type: actualBoxType)
        let functionArgument = arena.appendTemporary(type: actualFunctionType)
        let inlineTarget = KIRFunction(
            symbol: inlineSymbol,
            name: inlineName,
            params: [
                KIRParameter(symbol: SymbolID(rawValue: 100), type: expectedBoxType),
                KIRParameter(symbol: SymbolID(rawValue: 101), type: expectedFunctionType),
            ],
            returnType: expectedFunctionType,
            body: [],
            isSuspend: false,
            isInline: true
        )
        let module = KIRModule(files: [], arena: arena)
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            bindings: bindings,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineTypeSubstitution",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )

        let substitution = try #require(
            InlineTypeSubstitution.build(
                inlineTarget: inlineTarget,
                arguments: [boxArgument, functionArgument],
                module: module,
                ctx: ctx
            )
        )

        let expectedConcreteBox = types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(types.makeNullable(types.stringType))],
            nullability: .nullable
        )))
        #expect(substitution.applying(to: expectedBoxType, in: ctx) == expectedConcreteBox)
        #expect(substitution.applying(to: tType, in: ctx) == types.stringType)

        let expectedConcreteFunction = types.make(.functionType(FunctionType(
            receiver: types.makeNullable(types.intType),
            params: [types.stringType],
            returnType: types.makeNullable(types.intType),
            nullability: .nullable
        )))
        #expect(substitution.applying(to: expectedFunctionType, in: ctx) == expectedConcreteFunction)
        #expect(substitution.soleSubstitutedType == nil)
        #expect(substitution.substitution.count == 3)
    }

    @Test
    func collectsOnlyMatchingShapesAndKeepsFirstBindings() throws {
        let types = TypeSystem()
        let symbols = (20...24).map { SymbolID(rawValue: Int32($0)) }
        let parameters = symbols.map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let variables = types.makeTypeVarBySymbol(Array(symbols.dropLast()))
        let nominal = SymbolID(rawValue: 10)
        let other = SymbolID(rawValue: 11)
        func box(_ symbol: SymbolID, _ arguments: TypeArg...) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: arguments)))
        }
        func function(_ receiver: TypeID?, _ parameters: [TypeID], _ result: TypeID) -> TypeID {
            types.make(.functionType(FunctionType(receiver: receiver, params: parameters, returnType: result)))
        }
        func kClass(_ type: TypeID) -> TypeID {
            types.make(.kClassType(KClassType(argument: type, nullability: .nullable)))
        }

        let expectedNominal = box(nominal, .invariant(parameters[0]), .star,
                                  .out(box(nominal, .in(parameters[0]))))
        let actualNominal = box(nominal, .star, .invariant(types.intType),
                                .invariant(box(nominal, .out(types.stringType))))
        let expectedFunction = function(parameters[1], [parameters[1], parameters[2]], parameters[2])
        let actualFunction = function(types.longType, [types.intType, types.booleanType], types.stringType)
        let substitution = try #require(LeanParser.inlineTypeSubstitutions(
            [
                (box(nominal, .invariant(parameters[3])), box(other, .invariant(types.intType))),
                (expectedNominal, actualNominal),
                (expectedFunction, types.makeNullable(actualFunction)),
                (kClass(parameters[3]), kClass(types.charType)),
                (parameters[0], types.intType),
                (parameters[4], types.intType),
            ],
            types: types, typeVarBySymbol: variables, variableCount: symbols.count - 1
        ))
        #expect(substitution == [
            TypeVarID(rawValue: 0): types.stringType,
            TypeVarID(rawValue: 1): types.longType,
            TypeVarID(rawValue: 2): types.booleanType,
            TypeVarID(rawValue: 3): types.charType,
        ])
    }

    @Test
    func buildsReifiedTokenValuesFromImportedSignatureIndices() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let package = interner.intern("inlineTokens")
        let inlineName = interner.intern("tokenized")
        let inlineSymbol = symbols.define(
            kind: .function,
            name: inlineName,
            fqName: [package, inlineName],
            declSite: nil,
            visibility: .public,
            flags: [.inlineFunction, .importedLibrary]
        )
        let typeParameterSymbols = ["T", "U"].map { name in
            let internedName = interner.intern(name)
            return symbols.define(
                kind: .typeParameter,
                name: internedName,
                fqName: [package, inlineName, internedName],
                declSite: nil,
                visibility: .private
            )
        }
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: types.unitType,
                typeParameterSymbols: typeParameterSymbols,
                reifiedTypeParameterIndices: [0, 1, 99]
            ),
            for: inlineSymbol
        )
        let sema = makeSemaModule(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics
        ).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineReifiedTokens",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let hiddenT = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameterSymbols[0])
        let hiddenU = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameterSymbols[1])
        let tokenT = KIRExprID(rawValue: 10)
        let tokenU = KIRExprID(rawValue: 11)
        let target = KIRFunction(
            symbol: inlineSymbol,
            name: inlineName,
            params: [
                KIRParameter(symbol: hiddenU, type: types.anyType),
                KIRParameter(symbol: hiddenT, type: types.anyType),
            ],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: true
        )

        let values = InlineReifiedTypeTokens.buildTypeParamTokenValues(
            inlineTarget: target,
            parameterValues: [hiddenT: tokenT, hiddenU: tokenU],
            ctx: ctx
        )

        #expect(values[typeParameterSymbols[0]] == tokenT)
        #expect(values[typeParameterSymbols[1]] == tokenU)
        #expect(values.count == 2)
    }
}
