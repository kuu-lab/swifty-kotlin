#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testFunctionNameLabeledReturnLowersAsNonLocalReturn() throws {
        let ctx = try kirContext(from: """
        inline fun invokeBlock(block: () -> Unit) { block() }
        inline fun String.tryIt(block: () -> Unit) { block() }
        fun named(): Int {
            invokeBlock { return@named 17 }
            return -1
        }
        fun extensionCall(s: String) {
            s.tryIt { return@extensionCall }
        }
        fun lambdaLocal() {
            invokeBlock { return@invokeBlock }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try requireTestValue(ctx.kir, "expected KIR module")
        let lambdas = functionValueTargets(in: module)
        let nonLocalLambdas = lambdas.filter { function in
            function.body.contains { if case .nonLocalReturn = $0 { return true }; return false }
        }
        #expect(nonLocalLambdas.count == 2)
        #expect(nonLocalLambdas.allSatisfy { $0.isInlineOnly })
        #expect(lambdas.filter { !$0.isInlineOnly }.count == 1)
        try LoweringPhase().run(ctx)
        for name in ["named", "extensionCall", "lambdaLocal"] {
            let function = module.arena.declarations.compactMap { $0.function }.first {
                ctx.interner.resolve($0.name) == name
            }
            #expect(function != nil)
            #expect(function?.body.contains { if case .nonLocalReturn = $0 { return true }; return false } == false)
        }
    }


    @Test
    func testFunctionNameReturnThroughFinallyDoesNotReadAnUndefinedResult() throws {
        let ctx = try kirContext(from: """
        inline fun invokeBlock(block: () -> Unit) { block() }
        fun cleanup(value: Int) {}
        fun uncaptured(): Int {
            try {
                invokeBlock { try { return@uncaptured 17 } finally { cleanup(1) } }
            } finally { cleanup(2) }
            return -1
        }
        fun captured(value: Int): Int {
            try {
                invokeBlock { try { return@captured value } finally { cleanup(value) } }
            } finally { cleanup(value + 1) }
            return -1
        }
        fun unitReturn() {
            try { invokeBlock { return@unitReturn } } finally { cleanup(1) }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let module = try requireTestValue(ctx.kir, "expected KIR module")
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty)
    }

    @Test(arguments: ["return 42", "return@value 42"])
    func nestedInlineLambdaReturnKeepsLexicalFunctionTarget(returnStatement: String) throws {
        let context = try kirContext(from: """
        inline fun around(block: () -> Unit) { block() }
        inline fun value(): Int { around { around { \(returnStatement) } }; return -1 }
        fun main() { println(value()); println("after") }
        """, includeStdlib: true)
        let module = try #require(context.kir)
        let valueSymbol = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            if case let .function(function) = declaration { return function }
            return nil
        }.first { $0.name == context.interner.intern("value") }?.symbol)
        let targets = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            if case let .function(function) = declaration { return function }
            return nil
        }.flatMap(\.body).compactMap { instruction -> KIRReturnTarget? in
            if case let .nonLocalReturn(_, target) = instruction { return target }
            return nil
        }
        #expect(targets == [.function(valueSymbol)])
        try LoweringPhase().run(context)
        #expect(!context.diagnostics.hasError)
        let main = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            if case let .function(function) = declaration { return function }
            return nil
        }.first { $0.name == context.interner.intern("main") })
        #expect(!main.body.contains { if case .returnValue = $0 { return true }; return false })
        #expect(!main.body.contains { if case .nonLocalReturn = $0 { return true }; return false })
    }

    @Test
    func testBug209LowersUnlabeledLambdaReturnAsNonLocalReturn() throws {
        let source = """
            inline fun myRepeat(times: Int, action: (Int) -> Unit) {
                var i = 0
                while (i < times) {
                    action(i)
                    i += 1
                }
            }

            inline fun cross(crossinline action: () -> Unit) { action() }
            inline fun no(noinline action: () -> Unit) { action() }

            fun unlabeled(): Int {
                myRepeat(10) { i -> if (i == 3) return i }
                return -1
            }

            fun labeled(): Int {
                myRepeat(10) { i -> if (i == 3) return@myRepeat }
                return 42
            }
            """
        let ctx = try kirContext(from: source, includeStdlib: true)

        guard let module = ctx.kir else {
            Issue.record("expected KIR module")
            return
        }
        let crossSymbol = ctx.sema?.symbols.lookupByShortName(ctx.interner.intern("cross")).first
        let noSymbol = ctx.sema?.symbols.lookupByShortName(ctx.interner.intern("no")).first
        #expect(ctx.sema?.symbols.functionSignature(for: crossSymbol ?? .invalid)?.valueParameterAllowsNonLocalReturn == [false])
        #expect(ctx.sema?.symbols.functionSignature(for: noSymbol ?? .invalid)?.valueParameterAllowsNonLocalReturn == [false])
        let lambdaFunctions = functionValueTargets(in: module)
        let lambdasWithNonLocalReturn = lambdaFunctions.filter { function in
            function.body.contains { instruction in
                if case .nonLocalReturn = instruction { return true }
                return false
            }
        }
        #expect(lambdasWithNonLocalReturn.count == 1)
        #expect(lambdasWithNonLocalReturn.first?.isInlineOnly == true,
                "A lambda carrying nonLocalReturn must never be emitted standalone")
        #expect(lambdaFunctions.filter { function in
            !function.body.contains { instruction in
                if case .nonLocalReturn = instruction { return true }
                return false
            }
        }.allSatisfy { !$0.isInlineOnly },
        "A lambda that only has a normal or labeled return must remain emittable")
        #expect(lambdasWithNonLocalReturn.first?.body.contains { instruction in
            if case .returnValue = instruction { return true }
            return false
        } == true, "The implicit lambda tail return must remain a normal return")

        try LoweringPhase().run(ctx)

        let loweredFunctions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let unlabeledFunction = loweredFunctions.first { $0.name == ctx.interner.intern("unlabeled") }
        let labeledFunction = loweredFunctions.first { $0.name == ctx.interner.intern("labeled") }
        #expect(unlabeledFunction != nil)
        #expect(labeledFunction != nil)
        #expect(unlabeledFunction?.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        } == false, "InlineLowering must consume BUG-209 nonLocalReturn instructions")
        #expect(labeledFunction?.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        } == false, "return@myRepeat must stay lambda-local")
    }

    @Test
    func testInlineLoweringConvertsNonLocalReturnValueToCallerReturn() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSym = SymbolID(rawValue: 400)
        let inlineSym = SymbolID(rawValue: 401)
        let inlineParamSym = SymbolID(rawValue: 402)

        let inlineArgExpr = arena.appendExpr(.temporary(0))
        let callerArg = arena.appendExpr(.temporary(1))
        let callerResult = arena.appendExpr(.temporary(2))

        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("runAndReturn"),
            params: [KIRParameter(symbol: inlineParamSym, type: types.make(.primitive(.int, .nonNull)))],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: inlineArgExpr, value: .symbolRef(inlineParamSym)),
                .nonLocalReturn(inlineArgExpr),
            ],
            isSuspend: false,
            isInline: true
        )

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: callerArg, value: .intLiteral(99)),
                .call(
                    symbol: inlineSym,
                    callee: interner.intern("runAndReturn"),
                    arguments: [callerArg],
                    result: callerResult,
                    canThrow: false
                ),
                .returnValue(callerResult),
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(inlineFn))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])],
            arena: arena
        )

        try runLowering(module: module, interner: interner, moduleName: "InlineNonLocalReturn")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let returnValues = loweredCaller.body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(expr) = instruction else { return nil }
            return expr
        }
        #expect(returnValues.count >= 2, "Expected returnValue from both non-local return conversion and caller's own return")

        let calleeNames = extractCallees(from: loweredCaller.body, interner: interner)
        #expect(!calleeNames.contains("runAndReturn"), "Inline call should be expanded")

        let hasNonLocalReturn = loweredCaller.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        #expect(!hasNonLocalReturn, "nonLocalReturn should have been converted to returnValue")
    }

    @Test
    func testInlineLoweringConvertsNonLocalReturnUnitToCallerReturnUnit() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSym = SymbolID(rawValue: 500)
        let inlineSym = SymbolID(rawValue: 501)

        let callerResult = arena.appendExpr(.temporary(0))

        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("earlyExit"),
            params: [],
            returnType: types.unitType,
            body: [
                .nonLocalReturn(nil),
            ],
            isSuspend: false,
            isInline: true
        )

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(
                    symbol: inlineSym,
                    callee: interner.intern("earlyExit"),
                    arguments: [],
                    result: callerResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(inlineFn))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])],
            arena: arena
        )

        try runLowering(module: module, interner: interner, moduleName: "InlineNonLocalReturnUnit")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let returnUnitCount = loweredCaller.body.filter { instruction in
            if case .returnUnit = instruction { return true }
            return false
        }.count
        #expect(returnUnitCount >= 2, "Expected returnUnit from both non-local return conversion and caller's own return")

        let calleeNames = extractCallees(from: loweredCaller.body, interner: interner)
        #expect(!calleeNames.contains("earlyExit"), "Inline call should be expanded")

        let hasNonLocalReturn = loweredCaller.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        #expect(!hasNonLocalReturn, "nonLocalReturn should have been lowered away")
    }

    @Test
    func testInlineLoweringPreservesMixedNormalAndNonLocalReturnPaths() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSym = SymbolID(rawValue: 600)
        let inlineSym = SymbolID(rawValue: 601)
        let inlineParamSym = SymbolID(rawValue: 602)

        let inlineArgExpr = arena.appendExpr(.temporary(0))
        let zeroExpr = arena.appendExpr(.temporary(1))
        let callerArg = arena.appendExpr(.temporary(2))
        let callerResult = arena.appendExpr(.temporary(3))
        let oneExpr = arena.appendExpr(.temporary(4))

        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("conditionalReturn"),
            params: [KIRParameter(symbol: inlineParamSym, type: types.make(.primitive(.int, .nonNull)))],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: inlineArgExpr, value: .symbolRef(inlineParamSym)),
                .constValue(result: zeroExpr, value: .intLiteral(0)),
                .jumpIfEqual(lhs: inlineArgExpr, rhs: zeroExpr, target: 10),
                .nonLocalReturn(inlineArgExpr),
                .label(10),
                .constValue(result: oneExpr, value: .intLiteral(1)),
                .returnValue(oneExpr),
            ],
            isSuspend: false,
            isInline: true
        )

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: callerArg, value: .intLiteral(42)),
                .call(
                    symbol: inlineSym,
                    callee: interner.intern("conditionalReturn"),
                    arguments: [callerArg],
                    result: callerResult,
                    canThrow: false
                ),
                .returnValue(callerResult),
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(inlineFn))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])],
            arena: arena
        )

        try runLowering(module: module, interner: interner, moduleName: "InlineMixedReturn")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let returnValues = loweredCaller.body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(expr) = instruction else { return nil }
            return expr
        }
        #expect(
            returnValues.count >= 2,
            "Expected returns from both non-local path and caller's own return"
        )

        let labels = loweredCaller.body.compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        }
        #expect(labels.count >= 2, "Expected remapped body label and exit label")
        #expect(Set(labels).count == labels.count, "All labels should be unique after remapping")

        let hasNonLocalReturn = loweredCaller.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        #expect(!hasNonLocalReturn, "nonLocalReturn should have been lowered away")

        let calleeNames = extractCallees(from: loweredCaller.body, interner: interner)
        #expect(!calleeNames.contains("conditionalReturn"))
    }

    @Test
    func testInlineLoweringWithoutNonLocalReturnIsUnchanged() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSym = SymbolID(rawValue: 700)
        let inlineSym = SymbolID(rawValue: 701)
        let inlineParamSym = SymbolID(rawValue: 702)
        let addSym = SymbolID(rawValue: 703)
        let addName = interner.intern("fixtureAdd")

        let inlineArg = arena.appendExpr(.temporary(0))
        let inlineOne = arena.appendExpr(.temporary(1))
        let inlineSum = arena.appendExpr(.temporary(2))
        let callerArg = arena.appendExpr(.temporary(3))
        let callerResult = arena.appendExpr(.temporary(4))

        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("addOne"),
            params: [KIRParameter(symbol: inlineParamSym, type: types.make(.primitive(.int, .nonNull)))],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: inlineArg, value: .symbolRef(inlineParamSym)),
                .constValue(result: inlineOne, value: .intLiteral(1)),
                .call(symbol: addSym, callee: addName, arguments: [inlineArg, inlineOne], result: inlineSum, canThrow: false),
                .returnValue(inlineSum),
            ],
            isSuspend: false,
            isInline: true
        )
        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.make(.primitive(.int, .nonNull)),
            body: [
                .constValue(result: callerArg, value: .intLiteral(10)),
                .call(symbol: inlineSym, callee: interner.intern("addOne"), arguments: [callerArg], result: callerResult, canThrow: false),
                .returnValue(callerResult),
            ],
            isSuspend: false,
            isInline: false
        )

        // An opaque helper call keeps this inline-expansion fixture independent
        // of whichever runtime helper represents integer addition.
        let lhs = SymbolID(rawValue: 704)
        let rhs = SymbolID(rawValue: 705)
        let intType = types.make(.primitive(.int, .nonNull))
        let lhsExpr = arena.appendExpr(.symbolRef(lhs), type: intType)
        let rhsExpr = arena.appendExpr(.symbolRef(rhs), type: intType)
        let sum = arena.appendExpr(.temporary(5), type: intType)
        let addFn = KIRFunction(
            symbol: addSym,
            name: addName,
            params: [KIRParameter(symbol: lhs, type: intType), KIRParameter(symbol: rhs, type: intType)],
            returnType: intType,
            body: [.binary(op: .add, lhs: lhsExpr, rhs: rhsExpr, result: sum), .returnValue(sum)],
            isSuspend: false,
            isInline: false
        )
        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(inlineFn))
        let addID = arena.appendDecl(.function(addFn))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID, addID])],
            arena: arena
        )

        try runLowering(module: module, interner: interner, moduleName: "InlineNoNonLocal")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let calleeNames = extractCallees(from: loweredCaller.body, interner: interner)
        #expect(!calleeNames.contains("addOne"))
        let clonedCalls = loweredCaller.body.compactMap { instruction -> ([KIRExprID], KIRExprID)? in
            guard case let .call(symbol, _, arguments, result?, _, _, _, _) = instruction,
                  symbol == addSym else { return nil }
            return (arguments, result)
        }
        #expect(clonedCalls.count == 1)
        let (arguments, result) = try #require(clonedCalls.first)
        #expect(arguments.count == 2)
        #expect(arguments.first == callerArg)
        let oneArgument = try #require(arguments.last)
        #expect(loweredCaller.body.contains { instruction in
            guard case let .constValue(id, .intLiteral(1)) = instruction else { return false }
            return id == oneArgument
        })
        #expect(loweredCaller.body.contains { instruction in
            guard case let .copy(from, to) = instruction else { return false }
            return from == result && to == callerResult
        })
        #expect(loweredCaller.body.contains { instruction in
            guard case let .returnValue(value) = instruction else { return false }
            return value == callerResult
        })

        let hasNonLocalReturn = loweredCaller.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        #expect(!hasNonLocalReturn)

        let labels = loweredCaller.body.compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        }
        #expect(labels.isEmpty, "No non-local return labels expected for normal inline expansion")
    }

    @Test
    func testInlineLoweringUnitBodyWithMixedNonLocalAndNormalReturn() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSym = SymbolID(rawValue: 800)
        let inlineSym = SymbolID(rawValue: 801)
        let inlineParamSym = SymbolID(rawValue: 802)

        let inlineArgExpr = arena.appendExpr(.temporary(0))
        let zeroExpr = arena.appendExpr(.temporary(1))
        let callerArg = arena.appendExpr(.temporary(2))
        let callerResult = arena.appendExpr(.temporary(3))

        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("maybeExit"),
            params: [KIRParameter(symbol: inlineParamSym, type: types.make(.primitive(.int, .nonNull)))],
            returnType: types.unitType,
            body: [
                .constValue(result: inlineArgExpr, value: .symbolRef(inlineParamSym)),
                .constValue(result: zeroExpr, value: .intLiteral(0)),
                .jumpIfEqual(lhs: inlineArgExpr, rhs: zeroExpr, target: 10),
                .nonLocalReturn(nil),
                .label(10),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: true
        )

        let callerFn = KIRFunction(
            symbol: callerSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .constValue(result: callerArg, value: .intLiteral(1)),
                .call(
                    symbol: inlineSym,
                    callee: interner.intern("maybeExit"),
                    arguments: [callerArg],
                    result: callerResult,
                    canThrow: false
                ),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(callerFn))
        _ = arena.appendDecl(.function(inlineFn))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])],
            arena: arena
        )

        try runLowering(module: module, interner: interner, moduleName: "InlineUnitMixedReturn")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let calleeNames = extractCallees(from: loweredCaller.body, interner: interner)
        #expect(!calleeNames.contains("maybeExit"), "Inline call should be expanded")

        let hasNonLocalReturn = loweredCaller.body.contains { instruction in
            if case .nonLocalReturn = instruction { return true }
            return false
        }
        #expect(!hasNonLocalReturn, "nonLocalReturn should have been lowered away")

        let labels = Set(loweredCaller.body.compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        })
        let jumpTargets = Set(loweredCaller.body.compactMap { instruction -> Int32? in
            guard case let .jump(target) = instruction else { return nil }
            return target
        })
        let exitLabelsWithIncomingEdges = labels.intersection(jumpTargets)
        #expect(!exitLabelsWithIncomingEdges.isEmpty,
                "Expected an exit label with incoming jump from the normal-return branch")

        let returnUnitCount = loweredCaller.body.filter { instruction in
            if case .returnUnit = instruction { return true }
            return false
        }.count
        #expect(returnUnitCount >= 1,
                "Expected at least one returnUnit from non-local return conversion")
    }
}
#endif
