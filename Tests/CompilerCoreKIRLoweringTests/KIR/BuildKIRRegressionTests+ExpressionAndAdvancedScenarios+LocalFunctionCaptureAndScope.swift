#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {

    private static let _sharedLocalFunctionCtx = Result<CompilationContext, any Error> {
        let sources: [String] = [
            """
            package sample0
            fun outer(): Int {
                fun middle(): Int {
                    fun inner(): Int = 7
                    return inner()
                }
                return middle()
            }
            fun main0() = outer()
            """,
            """
            package sample1
            fun main1(): Int {
                fun compute(x: Int): Int {
                    val doubled = x * 2
                    return doubled + 1
                }
                return compute(10)
            }
            """,
            """
            package sample2
            fun main2(): Int {
                fun square(n: Int): Int = n * n
                val a = square(3)
                val b = square(4)
                return a + b
            }
            """,
            """
            package sample3
            fun main3(): Int {
                val outer = 10
                fun addOuter(x: Int): Int = x + outer
                return addOuter(5)
            }
            """,
            """
            package sample4
            fun outer(): Int {
                fun middle(): Int {
                    val x = 5
                    fun inner(): Int = x + 1
                    return inner()
                }
                return middle()
            }
            fun main4() = outer()
            """,
            """
            package sample5
            fun main5(): Int {
                fun outer(x: Int): Int {
                    fun inner(y: Int) = x + y
                    return inner(10)
                }
                return outer(5)
            }
            """,
            """
            package sample6
            fun main6(): Int {
                var counter = 0
                fun increment() {
                    counter++
                }
                increment()
                increment()
                return counter
            }
            """,
            """
            package sample7
            fun main7(): Int {
                var counter = 0
                fun increment() {
                    counter++;
                }
                increment();
                increment();
                return counter
            }
            """,
            """
            package sample8
            fun compute(): Int {
                val a = 10
                val b = 20
                fun sum(): Int = a + b
                return sum()
            }
            fun main8() = compute()
            """,
            """
            package sample10
            fun main10(): Int {
                val x = 10
                fun g(): Int = x
                fun h(): Int = g()
                return h()
            }
            """,
            """
            package sample11
            fun main11(): Int {
                val x = 1 + 2
                fun g(): Int = x
                fun h(): Int = g()
                return h()
            }
            """,
            """
            package sample12
            fun main12(p: Int): Int {
                fun g(): Int = p
                fun h(): Int = g()
                return h()
            }
            """,
            """
            package sample13
            fun main13() {
                val limit = 10
                fun countdown(n: Int): Int {
                    if (n <= 0) return limit
                    return countdown(n - 1)
                }
                countdown(5)
            }
            """,
            """
            package sample14
            suspend fun delayedValue(v: Int): Int = v

            suspend fun outerSuspendHost(value: Int): Int {
                suspend fun localSuspendBridge(value: Int): Int = delayedValue(value)
                return localSuspendBridge(value)
            }

            suspend fun main14(): Int = outerSuspendHost(1)
            """,
            """
            package sample15
            fun String.shadowName(): String = "extension"
            fun main15(): String {
                fun shadowName(): String = "local"
                return shadowName()
            }
            """
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: true)
        try runToKIR(ctx)
        return ctx
    }

    private func sharedLocalFunctionCtx() throws -> CompilationContext {
        try Self._sharedLocalFunctionCtx.get()
    }

    private static let _sharedLocalFunctionErrorCtx = Result<CompilationContext, any Error> {
        let sources: [String] = [
            """
            package sample9
            fun first(): Int {
                fun helper(): Int = 1
                return helper()
            }
            fun second(): Int {
                return helper()
            }
            """
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: true)
        try runToKIR(ctx)
        return ctx
    }

    private func sharedLocalFunctionErrorCtx() throws -> CompilationContext {
        try Self._sharedLocalFunctionErrorCtx.get()
    }

    @Test
    func testSharedLocalFunctionProgramsCompileToKIR() throws {
        let ctx = try sharedLocalFunctionCtx()
        #expect(!(ctx.diagnostics.hasError), "Unexpected diagnostics in local function programs: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        #expect(module.functionCount >= 4)
    }

    @Test
    func testSuspendLocalFunctionGeneratesSuspendKIRFunction() throws {
        let ctx = try sharedLocalFunctionCtx()

        #expect(
            !(ctx.diagnostics.hasError),
            "Suspend local function should compile into KIR without errors: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let allFunctions = findAllKIRFunctions(in: module)

        let localSymbol = try sourceSymbol(named: "localSuspendBridge", in: ctx)
        let outerSymbol = try sourceSymbol(named: "outerSuspendHost", in: ctx)
        let localSuspendFunction = try #require(allFunctions.first(where: { function in
            function.symbol == localSymbol
        }))
        #expect(localSuspendFunction.isSuspend, "Expected local suspend function KIR node to preserve isSuspend flag.")

        let outerSuspendFunction = try #require(allFunctions.first(where: { function in
            function.symbol == outerSymbol
        }))
        #expect(callsSymbol(localSymbol, in: outerSuspendFunction.body),
                "Expected outer suspend function to call the local suspend function before lowering.")
    }

    @Test
    func testLocalFunctionScopeDoesNotLeakBetweenTopLevelFunctions() throws {
        let ctx = try sharedLocalFunctionErrorCtx()
        #expect(
            ctx.diagnostics.hasError,
            "Local function should not be visible outside its defining top-level function: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
    }

    @Test
    func testStoredLambdaCapturingLocalFunctionWithNestedFunction() throws {
        let source = """
        fun outer(): Int {
            fun inner(p: Int): Int {
                fun grand(c: Int): Int = c + 1
                return grand(p * p)
            }
            val f: () -> Int = { -> inner(7) }
            return f()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Stored lambda capturing local function with nested function should compile: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        #expect(module.functionCount >= 3)
    }

    @Test
    func testWhileBodyLocalFunctionCaptureCellDominatesLoop() throws {
        let source = """
        fun main() {
            var j = 0
            while (j < 3) {
                fun f(): Int = j
                j++
            }
            println("done")
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "while-body local function capture should compile: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let mainName = KnownCompilerNames(interner: ctx.interner).main
        let main = try #require(findAllKIRFunctions(in: module).first { $0.name == mainName })

        var labelIndexByID: [Int32: Int] = [:]
        for (index, instruction) in main.body.enumerated() {
            if case let .label(label) = instruction {
                labelIndexByID[label] = index
            }
        }
        var loopHeadIndex: Int?
        for (index, instruction) in main.body.enumerated() {
            guard case let .jump(target) = instruction,
                  let targetIndex = labelIndexByID[target],
                  targetIndex < index
            else {
                continue
            }
            loopHeadIndex = targetIndex
            break
        }
        let headIndex = try #require(loopHeadIndex, "expected the while loop back-edge")

        // Identify the cell through the loop's condition and its dominating
        // definition rather than the spelling of the capture helpers.
        let condition = main.body[headIndex...].prefix { instruction in
            if case .jumpIfEqual = instruction { return false }
            return true
        }
        let readsDominatingCell = condition.contains { instruction in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  arguments.count == 2, module.arena.expr(arguments[1]) == .intLiteral(0)
            else { return false }
            return main.body[..<headIndex].contains { definition in
                guard case let .call(_, _, allocationArguments, cell?, _, _, _, _) = definition,
                      allocationArguments.count == 1
                else { return false }
                return cell == arguments[0] && module.arena.expr(allocationArguments[0]) == .intLiteral(1)
            }
        }
        #expect(readsDominatingCell, "The loop condition must read the shared capture cell defined before the loop.")
    }

    @Test
    func testNestedLocalFunctionDefaultParamCapturesOuterLocal() throws {
        let source = """
        fun box(): String {
            val x = "OK"
            fun outer(): String {
                fun bar(y: String = x): String = y
                return bar()
            }
            return outer()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Nested local function default capture should compile: \(ctx.diagnostics.diagnostics.map(\.message))")
        let sema = try #require(ctx.sema)
        let xSymbol = try sourceSymbol(named: "x", kind: .local, in: ctx)
        let outerSymbol = try sourceSymbol(named: "outer", in: ctx)
        let barSymbol = try sourceSymbol(named: "bar", in: ctx)
        #expect(
            sema.bindings.localFunctionCaptureSymbols(for: barSymbol) == [xSymbol],
            "bar's default expression must register `x` as a capture"
        )
        #expect(
            sema.bindings.localFunctionCaptureSymbols(for: outerSymbol) == [xSymbol],
            "outer must transitively capture `x` to forward it into bar"
        )
    }

    @Test
    func testLocalFunctionCapturingBoxedFunctionValue() throws {
        let sources: [String] = [
            """
            package sampleBoxAlias
            fun mainBoxAlias(): Int {
                val unrelated: () -> Int = { 30 }
                fun localAlias(): Int {
                    val x = unrelated
                    return x()
                }
                return localAlias()
            }
            """,
            """
            package sampleBoxDirect
            fun topBox(): Int = 7
            fun mainBoxDirect(): Int {
                val unrelated: (Int) -> Int = { it + topBox() }
                fun localDirect(): Int = unrelated(3)
                return localDirect()
            }
            """,
            """
            package sampleBoxReceiver
            class WrongArity(val seed: Int)
            fun mainBoxReceiver(): Int {
                val unrelated: WrongArity.() -> Int = { 30 }
                fun localReceiver(): Int {
                    val apply = unrelated
                    return WrongArity(6).seed
                }
                return localReceiver()
            }
            """,
            """
            package sampleBoxNested
            fun mainBoxNested(): Int {
                val unrelated: () -> Int = { 11 }
                fun outerBox(): Int {
                    fun innerBox(): Int = unrelated()
                    return innerBox()
                }
                return outerBox()
            }
            """,
            """
            package sampleBoxAnon
            fun mainBoxAnon(): Int {
                val unrelated: () -> Int = fun(): Int { return 5 }
                fun localAnon(): Int = unrelated()
                return localAnon()
            }
            """,
            """
            package sampleBoxRef
            fun mainBoxRef(): Int {
                val seed = 4
                fun helper(): Int = seed + 1
                val unrelated: () -> Int = ::helper
                fun localRef(): Int = unrelated()
                return localRef()
            }
            """
        ]
        let ctx = try kirContext(from: sources, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Local functions capturing boxed function values should compile: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let runtime = try RuntimeNames()

        let aliasBody = try findKIRFunctionBody(named: "localAlias", in: module, interner: ctx.interner)
        #expect(
            extractCallees(from: aliasBody, interner: ctx.interner).contains(try runtime.functionInvoke(arity: 0)),
            "Expected the captured box invoke to lower to kk_function_invoke_0"
        )
        let directBody = try findKIRFunctionBody(named: "localDirect", in: module, interner: ctx.interner)
        let invokes = kirCalls(to: .functionInvoke(arity: 1), in: directBody, interner: ctx.interner)
        let invoke = try #require(invokes.first)
        try #require(invoke.arguments.count == 2)
        let argument = invoke.arguments[1]
        let isLiteral = module.arena.expr(argument) == .intLiteral(3)
        let isAdaptedLiteral = kirCalls(in: directBody).contains { producer in
            producer.index < invoke.index && producer.result == argument
                && producer.arguments.count == 1 && module.arena.expr(producer.arguments[0]) == .intLiteral(3)
        }
        #expect(isLiteral || isAdaptedLiteral, "The captured callable must receive the explicit argument.")
        let result = try #require(invoke.result)
        #expect(directBody.contains(.returnValue(result)), "The captured callable must supply the return value.")
    }
}
#endif
