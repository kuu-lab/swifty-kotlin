#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private struct FlowTestFailure: Error, CustomStringConvertible {
    let description: String
}

@Suite
struct LoweringFlowCodegenTests {
    @Test
    func testBundledFlowOperatorsWinOverIntrinsicRewrite() throws {
        let source = """
        import kotlinx.coroutines.flow.*

        fun main() {
            runBlocking {
                val source = flow {
                    emit(1)
                    emit(2)
                }
                println(source.map { it * 2 }.toList())
                println(source.filter { it == 2 }.first())
                println(source.fold(0) { acc, value -> acc + value })
                println(source.reduce { acc, value -> acc + value })
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "FlowBundledPriority",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir, "KIR module not produced after lowering.")
            let allCallees = findAllKIRFunctions(in: module).flatMap { function in
                extractCallees(from: function.body, interner: ctx.interner)
            }

            #expect(containsKotlinCallee("toList", in: allCallees))
            #expect(containsKotlinCallee("first", in: allCallees))
            #expect(containsKotlinCallee("fold", in: allCallees))
            #expect(containsKotlinCallee("reduce", in: allCallees))

            try assertFlowExecutableOutput(
                source: source,
                moduleName: "FlowBundledPriorityExecutable",
                expectedStdout: "[2, 4]\n2\n3\n3\n"
            )
        }
    }

    @Test
    func testImportedFlowCollectorImplicitEmitUsesInterfaceDispatch() throws {
        let source = """
        import kotlinx.coroutines.flow.*

        suspend fun FlowCollector<Int>.emitTwice(value: Int) {
            emit(value)
            emit(value * 10)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "ImportedFlowCollectorDispatch",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let instructions = findAllKIRFunctions(in: module).flatMap(\.body)
            let emitDispatches = instructions.compactMap { instruction -> KIRDispatchKind? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                      isKotlinCallee(ctx.interner.resolve(callee), named: "emit")
                else { return nil }
                return dispatch
            }

            #expect(!emitDispatches.isEmpty)
            #expect(emitDispatches.allSatisfy {
                if case .itableDynamic = $0 { return true }
                return false
            })
            #expect(!instructions.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return isKotlinCallee(ctx.interner.resolve(callee), named: "emit")
            })
        }
    }

    @Test
    func testFlowBuilderEmitTakesPrecedenceOverEnclosingMember() throws {
        let source = try diffCaseSource("flow_emit_class_member_shadowing.kt", file: #filePath)
        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "FlowBuilderEmitReceiverPriority",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir, "KIR module not produced after lowering.")
            let instructions = findAllKIRFunctions(in: module).flatMap(\.body)
            let explicitMemberEmitCalls = instructions.filter { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == "emit"
            }
            #expect(explicitMemberEmitCalls.count == 1)
        }
    }

    @Test
    func testOnEmptyPreservesEmitAndEmitAllOrder() throws {
        let source = try diffCaseSource("flow_onempty_emit_all.kt", file: #filePath)

        try assertFlowExecutableOutput(
            source: source,
            moduleName: "OnEmptyMixedEmissions",
            expectedStdout: """
            [7, 8, 9]
            [8, 9, 7]
            [7, 8, 9]
            fallbackCalls:0
            [1, 2, 3, 4, 5, 6, 7]
            [1, 2, 3, 4, 5, 6, 7]
            fallbackCalls:2
            [null, 8, null, 9]
            [10]
            calls:0
            [10]
            [7, 8, 9]
            value:7
            failure:nested

            """,
            useSourceStdlib: false
        )
    }

    @Test(arguments: [2, 3, 4, 5])
    func testCapturedSuspendFunctionAvoidsUnresolvedDirectCall(arity: Int) throws {
        let parameterTypes = Array(repeating: "Int", count: arity).joined(separator: ", ")
        let arguments = (["initial"] + Array(repeating: "value", count: arity - 1)).joined(separator: ", ")
        let source = """
        interface TestFlow

        suspend fun TestFlow.collect(collector: suspend (Int) -> Unit) {}

        suspend fun TestFlow.fold(
            initial: Int,
            operation: suspend (\(parameterTypes)) -> Int
        ): Int {
            collect { value -> operation(\(arguments)) }
            return initial
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "FlowSuspendFunctionCapture", emit: .kirDump, includeStdlib: true)

        let module = try #require(ctx.kir, "KIR module not produced after lowering.")
        let allCallees = findAllKIRFunctions(in: module).flatMap { function in
            extractCallees(from: function.body, interner: ctx.interner)
        }

        #expect(!allCallees.contains("operation"))
    }

    @Test
    func testCapturedSuspendReceiverFunctionAvoidsUnresolvedDirectCall() throws {
        let source = """
        interface Collector

        suspend fun callPredicate(
            collector: Collector,
            predicate: suspend Collector.(Throwable, Long) -> Boolean
        ): Boolean = predicate(collector, IllegalStateException("retry"), 0L)
        """

        let ctx = try loweringContext(from: source, moduleName: "SuspendReceiverPredicate", emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(!callees.contains("predicate"))
    }

    @Test
    func testSuspendReceiverCallbackDispatchesImportedCollectorMember() throws {
        try assertFlowExecutableOutput(
            source: """
            import kotlinx.coroutines.flow.*

            class Printer : FlowCollector<Int> {
                override suspend fun emit(value: Int) { println(value) }
            }

            suspend fun send(collector: FlowCollector<Int>) { collector.emit(9) }

            suspend fun action(collector: FlowCollector<Int>, block: suspend FlowCollector<Int>.() -> Unit) {
                block(collector)
            }

            fun main() {
                runBlocking {
                    Printer().emit(8)
                    send(Printer())
                    val captured = 7
                    action(Printer()) { emit(captured) }
                }
            }
            """,
            moduleName: "SuspendReceiverCollectorDispatch",
            expectedStdout: "8\n9\n7\n"
        )
    }

    @Test
    func testSharedFlowOnSubscriptionRunsBeforeReplay() throws {
        try assertFlowExecutableOutput(
            source: """
            import kotlinx.coroutines.flow.*

            fun main() {
                runBlocking {
                    val shared = MutableSharedFlow<Int>(2)
                    shared.tryEmit(1)
                    shared.tryEmit(2)
                    val subscribed = shared.onSubscription { emit(0) }
                    println(subscribed.replayCache)
                    subscribed.take(3).collect { println(it) }
                    subscribed.take(3).collect { println(it) }
                }
            }
            """,
            moduleName: "SharedFlowOnSubscription",
            expectedStdout: "[1, 2]\n0\n1\n2\n0\n1\n2\n"
        )
    }

    @Test
    func testBundledFlowLoweringPreservesSourceBackedOperators() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*

        fun main() {
            runBlocking {
                flow<Int> {
                    emit(1)
                    emit(2)
                }.transform<Int, Int> {
                    emit(it * 2)
                    emit(it * 2 + 1)
                }
                    .collect { println(it) }
                val only = flow<Int> {
                    emit(7)
                }.single()
                println(only)
            }
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "FlowLoweringRewrite", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let module = try #require(ctx.kir, "KIR module not produced after lowering.")
        let allCallees = findAllKIRFunctions(in: module).filter { !$0.isInlineOnly }
            .flatMap { extractCallees(from: $0.body, interner: ctx.interner) }
        let sema = try #require(ctx.sema)

        #expect(allCallees.contains("collect"))
        #expect(allCallees.contains("single"))
        #expect(allCallees.contains("transform"))
        #expect(!allCallees.contains("flow"))

        for function in findAllKIRFunctions(in: module) where !function.isInlineOnly {
            for instruction in function.body {
                guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                      ["transform", "emit", "collect"].contains(ctx.interner.resolve(callee))
                else { continue }
                let chosenSymbol = try #require(symbol, "Unresolved Flow call remains after lowering")
                #expect(sema.symbols.isSourceBackedSymbol(chosenSymbol))
                let declaration = try #require(sema.symbols.symbol(chosenSymbol))
                let fqName = declaration.fqName.map(ctx.interner.resolve).joined(separator: ".")
                #expect(fqName.hasPrefix("kotlinx.coroutines.flow."))
            }
        }

        try assertFlowExecutableOutput(
            source: source,
            moduleName: "FlowLoweringRewriteExecutable",
            expectedStdout: "2\n3\n4\n5\n7\n"
        )
    }

    @Test(arguments: [1, 2, 3, 4])
    func testSuspendReceiverCallableAllowsLatestCancellation(arity: Int) throws {
        let parameterTypes = Array(repeating: "Int", count: arity).joined(separator: ", ")
        let arguments = Array(repeating: "value", count: arity).joined(separator: ", ")
        let parameterNames = (0..<arity).map { "value\($0)" }.joined(separator: ", ")
        let source = """
        import kotlinx.coroutines.*

        class Sink {
            val items = mutableListOf<Int>()
            fun append(value: Int) { items.add(value) }
        }

        suspend fun latest(transform: suspend Sink.(\(parameterTypes)) -> Unit): List<Int> {
            val sink = Sink()
            coroutineScope {
                var previous: Job? = null
                for (value in listOf(1, 2)) {
                    previous?.cancel()
                    previous?.join()
                    previous = launch(start = CoroutineStart.UNDISPATCHED) {
                        sink.transform(\(arguments))
                    }
                }
                previous?.join()
            }
            return sink.items
        }

        fun main() {
            runBlocking {
                println(latest { \(parameterNames) ->
                    append(value0)
                    delay(20)
                    append(value0 * 10)
                })
            }
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "SuspendReceiverCancellation", emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let allCallees = functions.flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(!allCallees.contains("transform"))
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "SuspendReceiverCancellationExecutable",
            expectedStdout: "[1, 2, 20]\n"
        )
    }

    @Test
    func testSuspendProducerAndActorCallablesPreserveReceiverAndCaptures() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*

        fun main() = runBlocking {
            val base = 7
            val producer = produce {
                delay(1)
                send(base + 1)
                send(base * 10)
            }
            for (value in producer) println(value)
            val offset = 100
            val done = Channel<Int>(1)
            val worker = actor<Int> {
                for (value in channel) {
                    delay(1)
                    done.send(value + offset)
                }
            }
            worker.send(2)
            worker.close()
            println(done.receive())
        }
        """
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "SuspendProducerActorCallableExecutable",
            expectedStdout: "8\n70\n102\n"
        )
    }

    @Test
    func testBoxedRuntimeCallbacksExposeRawEntryPoints() throws {
        let source = """
        import kotlinx.io.*

        fun main() {
            val buffer = Buffer()
            val stream = buffer.asOutputStream()
            stream.write(65)
            stream.flush()
            stream.close()
            println(buffer.readByte())
        }
        """
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "BoxedRuntimeCallbackExecutable",
            expectedStdout: "65\n"
        )
    }

    @Test
    func testFlowLoweringLeavesNoUnresolvedIntrinsicCalls() throws {
        let source = """
        fun println(value: Any?) {}

        fun main() {
            runBlocking {
                flow {
                    emit(1)
                    emit(2)
                }.transform {
                    emit(it * 2)
                    emit(it * 2 + 1)
                }
                    .collect { println(it) }
                val only = flow {
                    emit(7)
                }.single()
                println(only)
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "FlowIntrinsicLoweringRewrite", emit: .kirDump,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)

            let module = try #require(ctx.kir, "KIR module not produced after lowering.")
            let allCallees = findAllKIRFunctions(in: module).flatMap { extractCallees(from: $0.body, interner: ctx.interner) }

            #expect(!allCallees.contains("flow"))
            #expect(!allCallees.contains("transform"))
            #expect(!allCallees.contains("collect"))
            #expect(!allCallees.contains("emit"))
            #expect(!allCallees.contains("single"))
        }
    }

    @Test(arguments: [true, false])
    func testCoroutineLoweringFlowCollectInjectsSuspendCollectorFunctionID(includeStdlib: Bool) throws {
        let source = """
        \(includeStdlib ? "import kotlinx.coroutines.flow.*" : "")
        fun observeCollector(value: Int) = value

        fun main() {
            runBlocking {
                flow {
                    emit(1)
                }.\(includeStdlib ? "collectCold" : "collect") {
                    delay(1)
                    observeCollector(it)
                }
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "FlowCollectSuspend", emit: .kirDump,
                includeStdlib: includeStdlib, allowDefaultStdlibLibrary: false
            )
            try runToLowering(ctx)
            try assertNoDiagnosticErrors(ctx)

            let module = try #require(ctx.kir, "KIR module not produced after lowering.")
            let allFunctions = findAllKIRFunctions(in: module)
            let collectCallArgs = allFunctions.flatMap { $0.body }.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                      arguments.count == 4,
                      case let .symbolRef(symbol)? = module.arena.expr(arguments[1]),
                      let function = allFunctions.first(where: { $0.symbol == symbol }),
                      extractCallees(from: function.body, interner: ctx.interner).contains("observeCollector")
                else { return nil }
                return arguments
            }
            let callArgs = try #require(collectCallArgs.first, "Flow collect must call the lowered collector")
            #expect(collectCallArgs.count == 1)
            guard case let .symbolRef(collectorSymbol)? = module.arena.expr(callArgs[1]) else {
                throw FlowTestFailure(description: "Flow collector argument must be a symbol reference.")
            }

            let collectorFunction = try #require(allFunctions.first { $0.symbol == collectorSymbol })
            #expect(!collectorFunction.isSuspend)
            #expect(collectorFunction.params.last?.type == collectorFunction.returnType)
            #expect(collectorFunction.body.contains {
                if case .jumpIfEqual = $0 { return true }
                return false
            }, "Collector must implement state dispatch after lowering")

            guard let functionIDExpr = module.arena.expr(callArgs[3]),
                  case let .intLiteral(functionID) = functionIDExpr
            else {
                throw FlowTestFailure(description: "Flow collector fourth argument must be a function ID literal.")
            }
            #expect(functionID != 0)
            #expect(functionID == Int64(collectorSymbol.rawValue))
        }
    }

    @Test
    func testFlowMapCollectExecutablePrintsExpectedOutput() throws {
        let source = """
        suspend fun runFlowCollectExecutable() {
            flow {
                emit(1)
                emit(2)
            }.map { it * 2 }
                .collect { println(it) }
        }

        fun main() {
            runBlocking { runFlowCollectExecutable() }
            return
        }
        """
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "FlowExecutable",
            expectedStdout: "2\n4\n",
            useSourceStdlib: false
        )
    }

    @Test
    func testNestedFlowCollectorsDoNotReenterTheInnerCollector() throws {
        let source = """
        fun main() {
            runBlocking {
                flow { emit(1); emit(2) }
                    .map { it * 2 }
                    .collect { println(it) }

                val values = flow { emit(1); emit(2); emit(3) }
                    .map { it * 10 }
                    .filter { it > 10 }
                    .toList()
                println(values)
            }
        }
        """
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "FlowNestedCollectorOwnership",
            expectedStdout: "2\n4\n[20, 30]\n",
            useSourceStdlib: false
        )
    }

    @Test(arguments: [true, false])
    func testCollectingColdFlowTwiceRunsBothCollectors(includeStdlib: Bool) throws {
        let source = """
        \(includeStdlib ? "import kotlinx.coroutines.flow.*" : "")

        suspend fun runFlowCollectTwice(): Int {
            val stream = flow {
                emit(1)
                emit(2)
            }.map { it * 2 }
            var first = 0
            var second = 0
            stream.collect { first = first * 10 + it }
            stream.collect { second = second * 10 + it }
            return first * 100 + second
        }

        fun main() {
            runBlocking {
                if (runFlowCollectTwice() != 2424) {
                    val missing: Any? = null
                    missing!!
                }
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let result = try runKotlinExecutable(
                inputPath: path,
                moduleName: "FlowColdExecutable",
                includeStdlib: includeStdlib,
                allowDefaultStdlibLibrary: false
            )
            #expect(result.exitCode == 0, "\(result.stderr)")
        }
    }

    @Test
    func testColdFlowPredicatesAwaitSuspendedCallbacks() throws {
        let source = try diffCaseSource("flow_suspend_predicates_cold.kt", file: #filePath)
        try assertFlowExecutableOutput(
            source: source,
            moduleName: "ColdFlowSuspendPredicates",
            expectedStdout: "[10, 20, 30]\n[40]\n[20, 30, 40]\n[10, 20, 30]\n1\n2\ncollector\n[10, 20]\n[20, 30]\n",
            useSourceStdlib: false
        )
    }

    private func assertFlowExecutableOutput(
        source: String,
        moduleName: String,
        expectedStdout: String,
        useSourceStdlib: Bool = false
    ) throws {
        try withTemporaryFile(contents: source) { path in
            let fileManager = FileManager.default
            let workDir = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fileManager.createDirectory(at: workDir, withIntermediateDirectories: true)
            defer { try? fileManager.removeItem(at: workDir) }
            let outputPath = workDir.appendingPathComponent("flow-executable").path

            let ctx = if useSourceStdlib {
                makeCompilationContext(
                    inputs: [path],
                    moduleName: moduleName,
                    emit: .executable,
                    outputPath: outputPath,
                    includeStdlib: true,
                    allowDefaultStdlibLibrary: false
                )
            } else {
                try makeArtifactCompilationContext(
                    inputs: [path],
                    moduleName: moduleName,
                    emit: .executable,
                    outputPath: outputPath
                )
            }
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let runResult = try CommandRunner.run(executable: outputPath, arguments: [])
            let normalizedStdout = runResult.stdout.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(runResult.exitCode == 0)
            #expect(normalizedStdout == expectedStdout)
        }
    }
}
#endif
