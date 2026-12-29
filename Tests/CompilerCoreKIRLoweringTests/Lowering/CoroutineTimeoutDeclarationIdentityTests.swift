@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineTimeoutDeclarationIdentityTests {
    #if canImport(Testing)
    @Test(arguments: ["withContext", "withTimeout", "withTimeoutOrNull"], [false, true])
    func scopeBlockLaunchRetainsPrefixCaptureAndEntryPointOrder(route: String, captured: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let intType = fixture.types.intType
        let mainSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["main"])
        let blockSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["block"])
        let captureSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["block", "capture"])
        let durationSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "time", "Duration"])
        let durationType = fixture.types.make(.classType(ClassType(classSymbol: durationSymbol, args: [], nullability: .nonNull)))
        let leading = arena.appendExpr(.intLiteral(10), type: route == "withContext" ? intType : durationType)
        let block = arena.appendExpr(.symbolRef(blockSymbol))
        let capture = arena.appendExpr(.intLiteral(42), type: intType)
        let result = arena.appendTemporary(type: intType)
        let thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        let returned = arena.appendExpr(captured ? .symbolRef(captureSymbol) : .intLiteral(7), type: intType)
        let main = KIRFunction(
            symbol: mainSymbol, name: fixture.interner.intern("main"), params: [], returnType: intType,
            body: [
                .constValue(result: leading, value: .intLiteral(10)),
                .constValue(result: block, value: .symbolRef(blockSymbol)),
                .constValue(result: capture, value: .intLiteral(42)),
                .call(callee: fixture.interner.intern(route), arguments: [leading, block] + (captured ? [capture] : []),
                      result: result, canThrow: true, thrownResult: thrown),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let suspendBlock = KIRFunction(
            symbol: blockSymbol, name: fixture.interner.intern("block"),
            params: captured ? [KIRParameter(symbol: captureSymbol, type: intType)] : [], returnType: intType,
            body: [.constValue(result: returned, value: captured ? .symbolRef(captureSymbol) : .intLiteral(7)), .returnValue(returned)],
            isSuspend: true, isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        let blockID = arena.appendDecl(.function(suspendBlock))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, blockID])], arena: arena)
        let ctx = makeKIRContext(moduleName: "ScopeBlockLaunch", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: mainSymbol))
        let calls = kirCalls(in: lowered.body)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let operation = route == "withContext" ? "with_context"
            : route == "withTimeout" ? "with_timeout" : "with_timeout_or_null_throwing"
        let launch = try #require(calls.first { $0.callee == runtime(operation) })
        let factory = try #require(calls.first { $0.callee == runtime("coroutine_continuation_new") })
        let slots = calls.filter { $0.callee == runtime("coroutine_launcher_arg_set") }
        try #require(launch.arguments.count == 3)
        #expect(factory.index < launch.index)
        #expect(launch.arguments[2] == factory.result)
        #expect(launch.result == result && launch.canThrow && launch.thrownResult == thrown)
        #expect(slots.count == (captured ? 1 : 0))
        if let slot = slots.first {
            try #require(slot.arguments.count == 3)
            #expect(slot.arguments[0] == factory.result && slot.arguments[2] == capture)
            #expect(arena.expr(slot.arguments[1]) == .intLiteral(0))
            #expect(factory.index < slot.index && slot.index < launch.index)
        }
        guard case let .symbolRef(entry)? = arena.expr(launch.arguments[1]) else {
            Issue.record("Expected a launcher entry point")
            return
        }
        let entryFunction = try #require(arena.function(for: entry))
        #expect(entryFunction.params.count == 1)
        if route == "withContext" {
            #expect(launch.arguments[0] == leading)
        } else {
            let conversion = try #require(calls.first { $0.callee == runtime("duration_inWholeMilliseconds") })
            #expect(conversion.index < factory.index)
            #expect(conversion.arguments == [leading] && conversion.result == launch.arguments[0])
        }
    }
    #endif

    @Test
    func ordinaryFunctionsWithTimeoutPrefixesKeepSelectedCalls() throws {
        let ctx = try kirContext(from: """
        package sample
        fun withTimeout_user(time: Int, block: suspend () -> Int): Int = time + 100
        fun withTimeoutOrNull_user(time: Int, block: suspend () -> Int): Int = time + 200
        fun ordinaryTimeout(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeout_user(1, callback)
        }
        fun ordinaryTimeoutOrNull(): Int {
            val callback: suspend () -> Int = { 7 }
            return withTimeoutOrNull_user(2, callback)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, target) in [
                ("ordinaryTimeout", "withTimeout_user"),
                ("ordinaryTimeoutOrNull", "withTimeoutOrNull_user"),
            ] {
                let selected = try #require(sema.symbols.lookup(
                    fqName: ["sample", target].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 2
                })
            }
        }

        try checkSelectedCalls()
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}
