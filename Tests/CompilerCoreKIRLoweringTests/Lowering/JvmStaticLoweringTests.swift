@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JvmStaticLoweringTests {
    private static let annotation = "package kotlin.jvm\nannotation class JvmStatic"

    private static let source = """
    import kotlin.jvm.JvmStatic

    class Owner {
        companion object {
            @JvmStatic fun twice(value: Int): Int = value + value
            @JvmStatic fun tick() {}
            fun ordinary(): Int = 1
        }
    }

    fun use(): Int {
        Owner.tick()
        return Owner.twice(21) + Owner.Companion.ordinary()
    }
    """

    @Test
    func companionCallsUseStaticWrappersWithMatchingArgumentsAndReturns() throws {
        let context = try kirContext(from: [Self.annotation, Self.source], includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let originalTwice = try findKIRFunction(named: "twice", in: module, interner: context.interner)
        let originalTick = try findKIRFunction(named: "tick", in: module, interner: context.interner)
        let ordinary = try findKIRFunction(named: "ordinary", in: module, interner: context.interner)
        let companion = try #require(sema.symbols.parentSymbol(for: originalTwice.symbol))
        let owner = try #require(sema.symbols.parentSymbol(for: companion))
        let pass = JvmStaticLoweringPass()
        let kirContext = makeKIRContext(from: context)
        #expect(pass.shouldRun(module: module, ctx: kirContext))
        try pass.run(module: module, ctx: kirContext)

        let wrappers = findAllKIRFunctions(in: module).filter {
            sema.symbols.parentSymbol(for: $0.symbol) == owner
                && sema.symbols.symbol($0.symbol)?.flags.contains(.static) == true
        }
        let twice = try #require(wrappers.first { $0.name == originalTwice.name })
        let tick = try #require(wrappers.first { $0.name == originalTick.name })
        #expect(!wrappers.contains { $0.name == ordinary.name })
        for original in [originalTwice, originalTick, ordinary] {
            let retained = try #require(module.arena.function(for: original.symbol))
            #expect(retained.body == original.body)
            #expect(retained.instructionLocations == original.instructionLocations)
            let sharedBody = original.body.withUnsafeBufferPointer { before in
                retained.body.withUnsafeBufferPointer { before.baseAddress == $0.baseAddress }
            }
            #expect(sharedBody)
        }
        #expect(twice.params.map(\.symbol) == originalTwice.params.dropFirst().map(\.symbol))
        #expect(twice.params.count == 1)
        #expect(tick.params.isEmpty)
        #expect(sema.symbols.functionSignature(for: twice.symbol)?.receiverType == nil)

        let valueCall = try #require(twice.body.first {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == originalTwice.symbol }
            return false
        })
        guard case let .call(_, _, forwarded, result, _, _, _, _) = valueCall else {
            Issue.record("Expected the value wrapper to call the original member")
            return
        }
        let forwardedReceiver = try #require(forwarded.first)
        let forwardedValue = try #require(forwarded.last)
        let valueParameter = try #require(twice.params.first)
        let returned = try #require(result)
        #expect(forwarded.count == 2)
        #expect(module.arena.expr(forwardedReceiver) == .symbolRef(companion))
        #expect(module.arena.expr(forwardedValue) == .symbolRef(valueParameter.symbol))
        #expect(twice.body.contains(.returnValue(returned)))
        #expect(tick.body.contains(.returnUnit))
        #expect(tick.body.contains {
            guard case let .call(symbol, _, arguments, result, _, _, _, _) = $0 else { return false }
            return symbol == originalTick.symbol && arguments.count == 1 && result == nil
        })

        let caller = try findKIRFunction(named: "use", in: module, interner: context.interner)
        #expect(caller.body.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == twice.symbol && arguments.count == 1
        })
        #expect(caller.body.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == tick.symbol && arguments.isEmpty
        })
        #expect(caller.body.contains {
            switch $0 {
            case let .call(symbol, _, _, _, _, _, _, _), let .virtualCall(symbol, _, _, _, _, _, _, _):
                return symbol == ordinary.symbol
            default:
                return false
            }
        })
    }

    @Test
    func callRewritePreservesExceptionAndSuperMetadata() throws {
        let context = try kirContext(from: [Self.annotation, Self.source], includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let original = try findKIRFunction(named: "twice", in: module, interner: context.interner)
        let caller = try findKIRFunction(named: "use", in: module, interner: context.interner)
        let companion = try #require(sema.symbols.parentSymbol(for: original.symbol))
        let owner = try #require(sema.symbols.parentSymbol(for: companion))
        let receiver = module.arena.appendTemporary()
        let value = module.arena.appendTemporary()
        let result = module.arena.appendTemporary()
        let thrown = module.arena.appendTemporary()
        let unmatched = KIRInstruction.call(callee: original.name, arguments: [receiver], result: nil, canThrow: false)
        let probe: [KIRInstruction] = [
            .call(symbol: original.symbol, callee: original.name, arguments: [receiver, value], result: result,
                  canThrow: true, thrownResult: thrown, isSuperCall: true, qualifiedSuperType: owner),
            .call(symbol: original.symbol, callee: original.name, arguments: [], result: nil, canThrow: false),
            .virtualCall(symbol: original.symbol, callee: original.name, receiver: receiver, arguments: [value],
                         result: result, canThrow: true, thrownResult: thrown, dispatch: .vtable(slot: 0)),
            unmatched,
        ]
        let locations = Array(repeating: caller.sourceRange, count: probe.count)
        module.arena.transformFunctions { function in
            guard function.symbol == caller.symbol else { return function }
            var updated = function
            updated.replaceBody(probe, locations: locations)
            return updated
        }

        try JvmStaticLoweringPass().run(module: module, ctx: makeKIRContext(from: context))
        let wrapper = try #require(findAllKIRFunctions(in: module).first {
            $0.name == original.name && sema.symbols.parentSymbol(for: $0.symbol) == owner
        })
        let rewritten = try findKIRFunction(named: "use", in: module, interner: context.interner)
        #expect(rewritten.body == [
            .call(symbol: wrapper.symbol, callee: wrapper.name, arguments: [value], result: result,
                  canThrow: true, thrownResult: thrown, isSuperCall: true, qualifiedSuperType: owner),
            .call(symbol: wrapper.symbol, callee: wrapper.name, arguments: [], result: nil, canThrow: false),
            .call(symbol: wrapper.symbol, callee: wrapper.name, arguments: [value],
                  result: result, canThrow: true, thrownResult: thrown),
            unmatched,
        ])
        #expect(rewritten.instructionLocations == locations)
    }
}

@Suite
struct JvmOverloadsLoweringTests {
    @Test
    func trailingDefaultsDetermineWrapperOrder() throws {
        let annotation = "package kotlin.jvm\nannotation class JvmOverloads"
        let source = """
        import kotlin.jvm.JvmOverloads

        @JvmOverloads fun empty(): Int = 0
        @JvmOverloads fun noDefaults(a: Int, b: Int): Int = a + b
        @JvmOverloads fun interiorOnly(a: Int = 1, b: Int): Int = a + b
        @JvmOverloads fun suffix(a: Int, b: Int = 2, c: Int = 3): Int = a + b + c
        @JvmOverloads fun separated(a: Int = 1, b: Int, c: Int = 3): Int = a + b + c
        @JvmOverloads fun allDefaults(a: Int = 1, b: Int = 2): Int = a + b
        fun unannotated(a: Int = 1): Int = a
        """
        let context = try kirContext(from: [annotation, source], includeStdlib: false)
        let module = try #require(context.kir)
        let pass = JvmOverloadsLoweringPass()
        let kirContext = makeKIRContext(from: context)
        let cases: [(String, [Int])] = [
            ("empty", []), ("noDefaults", []), ("interiorOnly", []), ("suffix", [2, 1]),
            ("separated", [2]), ("allDefaults", [1, 0]), ("unannotated", [])
        ]
        let originals = try cases.map { entry in
            try findKIRFunction(named: entry.0, in: module, interner: context.interner)
        }
        #expect(pass.shouldRun(module: module, ctx: kirContext))
        try pass.run(module: module, ctx: kirContext)
        let functions = findAllKIRFunctions(in: module)
        for (original, entry) in zip(originals, cases) {
            let wrappers = functions.filter { $0.name == original.name && $0.symbol != original.symbol }
            #expect(wrappers.map { $0.params.count } == entry.1)
            for wrapper in wrappers {
                #expect(wrapper.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == SyntheticSymbolScheme.defaultStubSymbol(for: original.symbol)
                })
            }
        }
    }
}
