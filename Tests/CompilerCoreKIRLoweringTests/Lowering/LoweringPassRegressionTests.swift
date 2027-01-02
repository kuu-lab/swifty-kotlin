#if canImport(Testing)
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing
@testable import CompilerTestSupport

@Suite
struct LoweringPassRegressionTests {
    enum RuntimeCall: String {
        case bufferedReaderForEachLine = "__kk_buffered_reader_forEachLine"
        case bufferedReaderUseLines = "__kk_buffered_reader_useLines"
        case produceLaunch = "__kk_produce_launch"
        case sequenceBuilderBuildCoro = "__kk_sequence_builder_build_coro"
        case anyHashCode = "kk_any_hashCode"
        case anyMemberToString = "kk_any_member_to_string"
        case anyToString = "kk_any_to_string"
        case anyToStringThrowing = "__kk_any_to_string_throwing"
        case arrayGet = "kk_array_get"
        case arraySet = "kk_array_set"
        case boxIntStatic = "__kk_box_int_static"
        case boxLongNonnullStatic = "__kk_box_long_nonnull_static"
        case coroutineChildShareInterception = "kk_coroutine_child_share_interception"
        case coroutineContinuationNew = "kk_coroutine_continuation_new"
        case coroutineLauncherArgSet = "kk_coroutine_launcher_arg_set"
        case coroutineStateSetCompletion = "kk_coroutine_state_set_completion"
        case enumMakeEntriesListCached = "__kk_enum_make_entries_list_cached"
        case enumMakeValuesArray = "__kk_enum_make_values_array"
        case flowEmit = "kk_flow_emit"
        case functionInvoke = "kk_function_invoke"
        case functionValueClosureRaw = "kk_function_value_closure_raw"
        case functionValueFnPtr = "kk_function_value_fn_ptr"
        case kxminiRunBlockingWithCont = "kk_kxmini_run_blocking_with_cont"
        case nullablePrimitiveNe = "kk_nullable_primitive_ne"
        case objectNew = "kk_object_new"
        case opDne = "kk_op_dne"
        case opEq = "kk_op_eq"
        case opNe = "kk_op_ne"
        case rangeForInHasNext = "__kk_range_for_in_hasNext"
        case rangeForInIterator = "__kk_range_for_in_iterator"
        case rangeForInNext = "__kk_range_for_in_next"
        case rangeIterator = "__kk_range_iterator"
        case startCoroutineUninterceptedOrReturn = "kk_start_coroutine_unintercepted_or_return"
        case structuralEq = "kk_structural_eq"
        case structuralNe = "kk_structural_ne"
        case suspendCoroutine = "kk_suspend_coroutine"
        case withTimeoutOrNull = "kk_with_timeout_or_null"

        var name: String {
            guard let declaration = RuntimeABIExterns.externDecl(named: rawValue) else {
                Issue.record("Missing runtime ABI declaration: \(rawValue)")
                return "<missing runtime ABI: \(rawValue)>"
            }
            return declaration.name
        }
    }

    enum CompilerCall: String {
        case intRangeInductionAdd = "__kk_int_range_induction_add"
        case intRangeInductionLe = "__kk_int_range_induction_le"
        case forLowered = "kk_for_lowered"
        case lambdaInvoke = "kk_lambda_invoke"
        case opAdd = "kk_op_add"
        case opMul = "kk_op_mul"

        var name: String {
            guard let name = RuntimeABISpec.compilerInternalNonThrowingCalleeNames.first(where: { $0 == rawValue }) else {
                Issue.record("Missing compiler intrinsic declaration: \(rawValue)")
                return "<missing compiler intrinsic: \(rawValue)>"
            }
            return name
        }
    }

    func loweredSuspendFunction(
        originalNamed name: String,
        in module: KIRModule,
        interner: StringInterner
    ) throws -> KIRFunction {
        let wrapper = try findKIRFunction(named: name, in: module, interner: interner)
        return try loweredSuspendFunction(for: wrapper, in: module, interner: interner)
    }

    func loweredSuspendFunction(
        for wrapper: KIRFunction,
        in module: KIRModule,
        interner: StringInterner
    ) throws -> KIRFunction {
        let loweredNamePrefix = "kk_suspend_" + interner.resolve(wrapper.name)
        let loweredFunctions = findAllKIRFunctions(in: module).filter {
            $0.symbol != wrapper.symbol && interner.resolve($0.name).hasPrefix(loweredNamePrefix)
        }
        let loweredByID = Dictionary(uniqueKeysWithValues: loweredFunctions.map { (Int64($0.symbol.rawValue), $0) })
        let candidates = wrapper.body.compactMap { instruction -> KIRFunction? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let argument = arguments.first,
                  case let .intLiteral(rawValue) = module.arena.expr(argument)
            else { return nil }
            return loweredByID[rawValue]
        }
        return try #require(candidates.first, "Expected the wrapper to reference its lowered function by ID")
    }

    func closureWrapper(for lambda: SymbolID, in module: KIRModule) throws -> KIRFunction {
        let wrappers = findAllKIRFunctions(in: module).filter { function in
            function.symbol != lambda && function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == lambda
            }
        }
        #expect(wrappers.count == 1, "Expected exactly one forwarding closure wrapper")
        return try #require(wrappers.first)
    }

    func launcherThunks(in module: KIRModule, interner: StringInterner) -> [KIRFunction] {
        functionValueTargets(in: module).filter {
            interner.resolve($0.name).hasPrefix("kk_launcher_thunk_")
        }
    }

    func functionValueTargets(in module: KIRModule) -> [KIRFunction] {
        let functions = findAllKIRFunctions(in: module)
        let symbols = Set(module.arena.expressions.compactMap { expression -> SymbolID? in
            guard case let .symbolRef(symbol) = expression else { return nil }
            return symbol
        }).union(functions.flatMap { function in
            function.body.compactMap { instruction -> SymbolID? in
                guard case let .constValue(_, .symbolRef(symbol)) = instruction else { return nil }
                return symbol
            }
        })
        return functions.filter { symbols.contains($0.symbol) }
    }

    struct LoweringRewriteFixture {
        let interner: StringInterner
        let module: KIRModule
        let mainID: KIRDeclID
        let emptyID: KIRDeclID
    }

    func makeLoweringRewriteFixture() throws -> LoweringRewriteFixture {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let mainSym = SymbolID(rawValue: 10)
        let inlineSym = SymbolID(rawValue: 11)
        let suspendSym = SymbolID(rawValue: 12)
        let emptySym = SymbolID(rawValue: 13)

        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let v3 = arena.appendExpr(.temporary(3))
        let vFalse = arena.appendExpr(.boolLiteral(false))

        let mainFn = KIRFunction(
            symbol: mainSym,
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(callee: interner.intern(RuntimeCall.rangeIterator.name), arguments: [v0], result: v3, canThrow: false),
                .call(callee: interner.intern(CompilerCall.forLowered.name), arguments: [v3], result: v1, canThrow: false),
                .constValue(result: vFalse, value: .boolLiteral(false)),
                .jumpIfEqual(lhs: v0, rhs: vFalse, target: 800),
                .jump(801),
                .label(800),
                .copy(from: v3, to: v1),
                .label(801),
                .call(callee: interner.intern("get"), arguments: [v0], result: v1, canThrow: false),
                .call(callee: interner.intern("set"), arguments: [v0], result: v1, canThrow: false),
                .call(callee: interner.intern("<lambda>"), arguments: [v0], result: v1, canThrow: false),
                .call(callee: interner.intern("inlineTarget"), arguments: [], result: v1, canThrow: false),
                .call(callee: interner.intern("suspendTarget"), arguments: [], result: v1, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let inlineFn = KIRFunction(
            symbol: inlineSym,
            name: interner.intern("inlineTarget"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: true
        )
        let suspendFn = KIRFunction(
            symbol: suspendSym,
            name: interner.intern("suspendTarget"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(symbol: suspendSym, callee: interner.intern("suspendTarget"), arguments: [], result: v2, canThrow: false),
                .returnValue(v2),
            ],
            isSuspend: true,
            isInline: false
        )
        let emptyFn = KIRFunction(
            symbol: emptySym,
            name: interner.intern("empty"),
            params: [],
            returnType: types.unitType,
            body: [],
            isSuspend: false,
            isInline: false
        )

        let mainID = arena.appendDecl(.function(mainFn))
        _ = arena.appendDecl(.function(inlineFn))
        _ = arena.appendDecl(.function(suspendFn))
        let emptyID = arena.appendDecl(.function(emptyFn))
        let accessors = ["get", "set"].enumerated().map { index, name in
            arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 14 + Int32(index)),
                name: interner.intern(name),
                params: [KIRParameter(symbol: SymbolID(rawValue: 16 + Int32(index)), type: types.anyType)],
                returnType: types.unitType,
                body: [.returnUnit], isSuspend: false, isInline: false
            )))
        }
        let file = KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, emptyID] + accessors)
        let module = KIRModule(files: [file], arena: arena)

        try runLowering(module: module, interner: interner, moduleName: "Lowering")

        return LoweringRewriteFixture(interner: interner, module: module, mainID: mainID, emptyID: emptyID)
    }

    @Test
    func testLoweringRewritesMainCallSites() throws {
        let fixture = try makeLoweringRewriteFixture()

        let loweredMain = try requireTestValue(fixture.module.arena.decl(fixture.mainID)?.function, "expected lowered main function")

        let callees = extractCallees(from: loweredMain.body, interner: fixture.interner)
        #expect(callees.contains("get"), "Callees: \(callees)")
        #expect(callees.contains("set"), "Callees: \(callees)")
        #expect(loweredMain.body.contains { if case .jumpIfEqual = $0 { return true }; return false })
        #expect(loweredMain.body.contains { if case .copy = $0 { return true }; return false })
        #expect(!callees.contains("inlineTarget"), "Callees: \(callees)")
        let loweredSuspend = try loweredSuspendFunction(originalNamed: "suspendTarget", in: fixture.module, interner: fixture.interner)
        let loweredSuspendName = fixture.interner.resolve(loweredSuspend.name)
        #expect(!callees.contains("suspendTarget"), "Callees: \(callees)")
        #expect(loweredMain.body.contains { instruction in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let entryPoint = arguments.first,
                  case let .symbolRef(symbol) = fixture.module.arena.expr(entryPoint)
            else {
                return false
            }
            return symbol == loweredSuspend.symbol
        }, "Expected \(loweredSuspendName) as the wrapper entry point")
        let declaredCallees = Set(RuntimeABIExterns.allExterns.map(\.name))
            .union(RuntimeABISpec.compilerInternalNonThrowingCalleeNames)
            .union(RuntimeABISpec.compilerInternalBuiltinCalleeNames)
            .union(findAllKIRFunctions(in: fixture.module).map { fixture.interner.resolve($0.name) })
        #expect(Set(callees).subtracting(declaredCallees).isEmpty, "Callees: \(callees)")
    }

    @Test
    func testLoweringBuildsSuspendStateMachineAndThrowFlags() throws {
        let fixture = try makeLoweringRewriteFixture()
        let loweredSuspend = try loweredSuspendFunction(originalNamed: "suspendTarget", in: fixture.module, interner: fixture.interner)

        #expect(loweredSuspend.params.count == 1)
        #expect(loweredSuspend.isSuspend == false)

        let dispatchJumpCount = loweredSuspend.body.filter { instruction in
            if case .jumpIfEqual = instruction {
                return true
            }
            return false
        }.count
        #expect(dispatchJumpCount >= 2)

        let dispatchLabels = loweredSuspend.body.compactMap { instruction -> Int32? in
            if case let .label(id) = instruction {
                return id
            }
            return nil
        }
        #expect(dispatchLabels.contains(coroutineDispatchLabelBase))
        #expect(dispatchLabels.contains(coroutineDispatchLabelBase + 1))

        let hasSuspendGuard = loweredSuspend.body.contains { instruction in
            if case .returnIfEqual = instruction {
                return true
            }
            return false
        }
        #expect(hasSuspendGuard)
    }

    @Test
    func testImportedSuspendCallHasSuspendGuardAndResumeLabel() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let importedName = interner.intern("importedSuspend")
        let imported = symbols.define(
            kind: .function, name: importedName, fqName: [importedName],
            declSite: makeRange(), visibility: .public, flags: [.importedLibrary, .suspendFunction]
        )
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.unitType, isSuspend: true), for: imported)
        let importedLinkName = "kk_fn_importedSuspend"
        symbols.setExternalLinkName(importedLinkName, for: imported)
        let result = arena.appendTemporary(type: types.unitType)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 950), name: interner.intern("caller"), params: [], returnType: types.unitType,
            body: [
                .call(symbol: imported, callee: interner.intern(importedLinkName), arguments: [], result: result, canThrow: true),
                .returnValue(result),
            ], isSuspend: true, isInline: false
        )
        let callerID = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types, bindings: BindingTable(), diagnostics: diagnostics)
        try runLowering(module: module, interner: interner, moduleName: "ImportedSuspend", sema: sema.ctx, diagnostics: diagnostics)
        let lowered = try loweredSuspendFunction(originalNamed: "caller", in: module, interner: interner)
        #expect(lowered.body.contains { if case .returnIfEqual = $0 { return true }; return false })
        let callees = extractCallees(from: lowered.body, interner: interner)
        #expect(callees.contains(importedLinkName))
    }

    @Test
    func testLoweringNormalizesEmptyFunctionBody() throws {
        let fixture = try makeLoweringRewriteFixture()

        let loweredEmpty = try requireTestValue(fixture.module.arena.decl(fixture.emptyID)?.function, "expected lowered empty function")
        #expect(loweredEmpty.body.last == .returnUnit)
        #expect(!loweredEmpty.body.isEmpty)
    }

    @Test(arguments: [0, 1, 2])
    func testCoroutineLoweringRewritesOverloadedSuspendCallsByNameAndArity(extraNoArgCount: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let callerSymbol = SymbolID(rawValue: 950)
        let suspendNoArgSymbol = SymbolID(rawValue: 951)
        let suspendOneArgSymbol = SymbolID(rawValue: 952)
        let suspendOneArgParam = SymbolID(rawValue: 953)
        let suspendName = interner.intern("susp")

        let argValue = arena.appendExpr(.temporary(0))
        let noArgResult = arena.appendExpr(.temporary(1))
        let oneArgResult = arena.appendExpr(.temporary(2))

        let caller = KIRFunction(
            symbol: callerSymbol, name: interner.intern("main"), params: [], returnType: types.unitType,
            body: [
                .constValue(result: argValue, value: .intLiteral(42)),
                .call(callee: suspendName, arguments: [], result: noArgResult, canThrow: false),
                .call(callee: suspendName, arguments: [argValue], result: oneArgResult, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let suspendNoArg = KIRFunction(
            symbol: suspendNoArgSymbol, name: suspendName, params: [], returnType: types.unitType,
            body: [.returnUnit], isSuspend: true, isInline: false
        )
        let suspendOneArg = KIRFunction(
            symbol: suspendOneArgSymbol, name: suspendName,
            params: [KIRParameter(symbol: suspendOneArgParam, type: types.make(.primitive(.int, .nonNull)))],
            returnType: types.unitType, body: [.returnUnit], isSuspend: true, isInline: false
        )

        let callerID = arena.appendDecl(.function(caller))
        _ = arena.appendDecl(.function(suspendNoArg))
        _ = arena.appendDecl(.function(suspendOneArg))
        for offset in 0..<extraNoArgCount {
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 954 + Int32(offset)), name: suspendName, params: [],
                returnType: types.unitType, body: [.returnUnit], isSuspend: true, isInline: false
            )))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)

        try runLowering(module: module, interner: interner, moduleName: "CoroutineOverloadRewrite")

        let loweredCaller = try requireTestValue(module.arena.decl(callerID)?.function, "expected lowered caller function")

        let rawSuspendCalls = loweredCaller.body.filter { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else {
                return false
            }
            return callee == suspendName
        }
        #expect(rawSuspendCalls.count == (extraNoArgCount > 0 ? 1 : 0))
        #expect(rawSuspendCalls.allSatisfy { instruction in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == nil && arguments.isEmpty
        })

        let loweredTargets = try [suspendNoArg, suspendOneArg].map { original in
            let wrapper = try #require(findAllKIRFunctions(in: module).first { $0.symbol == original.symbol })
            return try loweredSuspendFunction(for: wrapper, in: module, interner: interner)
        }
        let thunks = launcherThunks(in: module, interner: interner)
        let validEntryPoints = Set(loweredTargets.map(\.symbol) + thunks.map(\.symbol))
        let rewrittenSuspendCalls = loweredCaller.body.compactMap { instruction -> SymbolID? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  arguments.count == 2,
                  case let .symbolRef(entryPoint) = module.arena.expr(arguments[0])
            else {
                return nil
            }
            return validEntryPoints.contains(entryPoint) ? entryPoint : nil
        }
        #expect(rewrittenSuspendCalls.count == (extraNoArgCount == 0 ? 2 : 1))

        let entryPoints = Set(rewrittenSuspendCalls)
        #expect(entryPoints.contains(loweredTargets[0].symbol) == (extraNoArgCount == 0))
        #expect(thunks.count == 1)
        let thunk = try #require(thunks.first)
        #expect(entryPoints.contains(thunk.symbol))
        #expect(thunk.body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == loweredTargets[1].symbol
        })
    }

    @Test
    func testCoroutineLoweringPreservesControlFlowAroundSuspendCalls() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let suspendSym = SymbolID(rawValue: 900)
        let lhs = arena.appendExpr(.temporary(0))
        let rhs = arena.appendExpr(.temporary(1))
        let callResult = arena.appendExpr(.temporary(2))

        let suspendFn = KIRFunction(
            symbol: suspendSym,
            name: interner.intern("suspendTarget"),
            params: [],
            returnType: types.unitType,
            body: [
                .label(10),
                .call(symbol: suspendSym, callee: interner.intern("suspendTarget"), arguments: [], result: callResult, canThrow: false),
                .jumpIfEqual(lhs: lhs, rhs: rhs, target: 20),
                .returnValue(lhs),
                .label(20),
                .returnValue(rhs),
            ],
            isSuspend: true,
            isInline: false
        )

        let suspendID = arena.appendDecl(.function(suspendFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [suspendID])], arena: arena)
        try runLowering(module: module, interner: interner, moduleName: "CoroutineCFG")

        let loweredSuspend = try loweredSuspendFunction(originalNamed: "suspendTarget", in: module, interner: interner)

        let labels = loweredSuspend.body.compactMap { instruction -> Int32? in
            if case let .label(id) = instruction {
                return id
            }
            return nil
        }
        #expect(labels.contains(coroutineDispatchLabelBase))
        #expect(labels.contains(coroutineDispatchLabelBase + 1))
        #expect(labels.contains(20))

        let hasOriginalBranch = loweredSuspend.body.contains { instruction in
            if case let .jumpIfEqual(_, _, target) = instruction {
                return target == 20
            }
            return false
        }
        #expect(hasOriginalBranch)
    }

    @Test
    func testConsolidatedLoweringSourceScenarios() throws {
        let sources: [String] = [
            """
            package sample0
            import kotlin.random.Random

            fun main_sample0() {
                val random = Random(7)
                val charValue = ('a'..'z').random(random)
                val intValue = (10..20).random(random)
                val longValue = (100L..110L).random(random)
                val uintValue = (10u..20u).random(random)
                val ulongValue = (100uL..110uL).random(random)
                println(charValue)
                println(intValue)
                println(longValue)
                println(uintValue)
                println(ulongValue)
            }
            """,
            """
            package sample1
            import kotlinx.coroutines.*
            suspend fun delayedValue_1(): Int {
                delay(1)
                return 42
            }
            fun main_sample1(): Any? = runBlocking { delayedValue_1() }
            """,
            """
            package sample2
            import kotlinx.coroutines.*

            suspend fun awaitAndJoin(d: Deferred<Int>, j: Job): Int {
                val value = d.await()
                j.join()
                return value
            }
            """,
            """
            package sample3
            import kotlinx.coroutines.*
            suspend fun delayedValue_3(): Int {
                delay(1)
                return 42
            }
            fun main_sample3(): Any? = runBlocking { coroutineScope { delayedValue_3() } }
            """,
            """
            package sample4
            import kotlinx.coroutines.*
            import kotlinx.coroutines.sync.*

            fun main_sample4() = runBlocking {
                val mutex = Mutex()
                println(mutex.withLock { 1 })
            }
            """,
            """
            package sample5
            import kotlinx.coroutines.*
            suspend fun delayedValue_5(v: Int): Int = v

            suspend fun outerSuspendHost(value: Int): Int {
                suspend fun localSuspendBridge(value: Int): Int = delayedValue_5(value)
                return localSuspendBridge(value)
            }

            fun main_sample5(): Any? = runBlocking { outerSuspendHost(42) }
            """,
            """
            package sample6
            import kotlinx.coroutines.*
            import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn

            suspend fun probe(): Any? {
                return suspendCoroutineUninterceptedOrReturn { cont ->
                    cont
                }
            }
            fun main_sample6(): Any? = runBlocking { probe() }
            """,
            """
            package sample7
            fun myCompare(a: Int, b: Int): Int = a - b

            fun interface Stringify {
                fun render(value: Int): String
            }

            fun label(value: Int): String = "v=" + value

            fun main_sample7() {
                val comparator = Comparator<Int>(::myCompare)
                println(comparator.compare(3, 5))
                println(Stringify(::label).render(42))
            }
            """
        ]

        let ctx = try loweringContext(from: sources, emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let allFunctions = findAllKIRFunctions(in: module)
        let allCallees = allFunctions.flatMap { function in
            extractCallees(from: function.body, interner: ctx.interner)
        }

        do {
            let body = try findKIRFunctionBody(named: "main_sample0", in: module, interner: ctx.interner)
            let allCallees = extractCallees(from: body, interner: ctx.interner)

            let randomCalls = body.compactMap { instruction -> (String, Int, Bool)? in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction else {
                    return nil
                }
                let name = ctx.interner.resolve(callee)
                guard name == "random"
                else {
                    return nil
                }
                return (name, arguments.count, canThrow)
            }

            #expect(randomCalls.count == 5, "Expected five source-backed range.random calls, got: \(randomCalls); all callees: \(allCallees)")
            #expect(randomCalls.allSatisfy { _, argumentCount, canThrow in
                argumentCount == 2 && canThrow
            }, "Expected source wrapper receiver + Random argument and canThrow=true, got: \(randomCalls); all callees: \(allCallees)")
        }
        do {
            let mainBody = try findKIRFunctionBody(named: "main_sample1", in: module, interner: ctx.interner)
            _ = try loweredSuspendFunction(originalNamed: "delayedValue_1", in: module, interner: ctx.interner)

            let mainCalls = extractCallees(from: mainBody, interner: ctx.interner)
            #expect(mainCalls.contains { $0 == "runBlocking" || $0 == "runBlocking$default" }, "Callees: \(mainCalls)")
        }
        do {
            _ = try loweredSuspendFunction(originalNamed: "awaitAndJoin", in: module, interner: ctx.interner)
        }
        do {
            let sema = try #require(ctx.sema)
            let unresolvedCalls = KIRVerifier.verify(module: module, symbols: sema.symbols, interner: ctx.interner)
                .filter { $0.kind == .unresolvableCallee }
            #expect(unresolvedCalls.isEmpty, "Unresolved lowering targets: \(unresolvedCalls)")
            let symbols = sema.symbols.allSymbols()
            let declaredCallees = Set(RuntimeABIExterns.allExterns.map(\.name))
                .union(RuntimeABISpec.compilerInternalNonThrowingCalleeNames)
                .union(RuntimeABISpec.compilerInternalBuiltinCalleeNames)
                .union(allFunctions.map { ctx.interner.resolve($0.name) })
                .union(symbols.map { ctx.interner.resolve($0.name) })
                .union(symbols.compactMap { sema.symbols.externalLinkName(for: $0.id) })
            let undeclaredRuntimeCallees = Set(allCallees.filter { name in
                (name.hasPrefix("kk_") || name.hasPrefix("__kk_"))
                    && !name.hasPrefix(RuntimeABISpec.compilerGeneratedLinkNamePrefix)
            }).subtracting(declaredCallees)
            #expect(undeclaredRuntimeCallees.isEmpty, "Undeclared runtime lowering targets: \(undeclaredRuntimeCallees.sorted())")
        }
        do {
            let loweredOuter = try loweredSuspendFunction(originalNamed: "outerSuspendHost", in: module, interner: ctx.interner)
            _ = try loweredSuspendFunction(originalNamed: "localSuspendBridge", in: module, interner: ctx.interner)

            let outerCallees = extractCallees(from: loweredOuter.body, interner: ctx.interner)
            #expect(!outerCallees.contains("localSuspendBridge"))
        }
        do {
            let probeBody = try loweredSuspendFunction(originalNamed: "probe", in: module, interner: ctx.interner).body

            let callees = extractCallees(from: probeBody, interner: ctx.interner)
            #expect(!callees.contains("suspendCoroutineUninterceptedOrReturn"), "callees: \(callees)")
        }
        do {
            _ = try findKIRFunctionBody(named: "main_sample7", in: module, interner: ctx.interner)

            let targets = try ["myCompare", "label"].map {
                try findKIRFunction(named: $0, in: module, interner: ctx.interner).symbol
            }
            let thunks = allFunctions.filter { function in
                function.body.contains { instruction in
                    guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                    return targets.contains(symbol)
                }
            }
            #expect(thunks.count == 2, "Expected a forwarding thunk for each callable reference")
            #expect(Set(thunks.map(\.params.count)) == [1, 2])
        }
    }

    @Test
    func testConsolidatedKIRSourceScenarios() throws {
        let sources: [String] = [
            """
            package sample8
            import kotlinx.coroutines.*

            suspend fun invokeZero(block: suspend () -> Int): Int = block()

            suspend fun invokeOne(block: suspend (Int) -> Int): Int = block(41)

            fun main_sample8() = runBlocking {
                val zero = invokeZero { 7 }
                val one = invokeOne { value -> value + 1 }
                println(zero)
                println(one)
            }
            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .kirDump, includeStdlib: true)
            try runToKIR(ctx)
            _ = try #require(ctx.kir)

            do {
                let diagnostics = ctx.diagnostics.diagnostics.map { "\($0.severity): \($0.message)" }

                #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error }, "Diagnostics: \(diagnostics)")
            }
        }
    }

    @Test
    func testSafeCallInlineResultIsMaterializedBeforeMerge() throws {
        let source = """
        fun main() {
            val nullableInput: String? = null
            println(nullableInput?.let { it.uppercase() })
        }
        """

        let ctx = try loweringContext(from: source, emit: .object, includeStdlib: true)
        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)

        let printlnCallIndex = mainBody.firstIndex { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else {
                return false
            }
            let calleeName = ctx.interner.resolve(callee)
            return calleeName == "println" && !arguments.isEmpty
        }
        let printlnCallInstruction = try #require(printlnCallIndex.map { mainBody[$0] }, "expected println call in main")
        guard case let .call(_, _, printlnArgs, _, _, _, _, _) = printlnCallInstruction else {
            return
        }
        let printlnArg = printlnArgs[0]

        let hasMaterializedSafeCallResult = mainBody[..<printlnCallIndex!].contains { instruction in
            if case let .copy(_, to) = instruction {
                return to == printlnArg
            }
            if case let .call(_, _, args, result, _, _, _, _) = instruction,
               let result,
               result == printlnArg
            {
                return !args.isEmpty
            }
            return false
        }
        #expect(hasMaterializedSafeCallResult, "safe-call inline result must be materialized before println")
    }
}

#endif
