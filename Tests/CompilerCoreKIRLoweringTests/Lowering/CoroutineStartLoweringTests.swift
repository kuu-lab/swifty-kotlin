@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Source-backed `async(start = CoroutineStart.X)` must pass X to the async
/// bridge, whose Deferred handle carries the block's result.
@Suite
struct AsyncStartModeLoweringTests {
    /// Scan the whole module: the builder lives in the lowered runBlocking
    /// lambda, and its receiver requires the continuation-aware scope bridge.
    private func launcherStartModes(startMode: String) throws -> [Int64] {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val deferred = async(start = CoroutineStart.\(startMode)) {
                println("body")
                7
            }
            println(deferred.await())
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })
            """
        )

        let module = try #require(ctx.kir)
        return try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_async_with_cont",
            legacyOperationPrefix: "kxmini_async", allowedLegacyOperations: ["kxmini_async_await"],
            in: module, interner: ctx.interner
        )
    }

    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testStartModeSelectsItsRuntimeLauncher(startMode: String, expected: Int64) throws {
        let modes = try launcherStartModes(startMode: startMode)
        #expect(
            modes == [expected],
            "CoroutineStart.\(startMode) must reach exactly one async builder with start \(expected); got: \(modes)"
        )
    }

    /// The capture-bearing shape must preserve the mode on the same
    /// continuation-aware bridge as the receiver-only shape.
    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testCapturingBlockSelectsWithContVariant(startMode: String, expected: Int64) throws {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val captured = 7
            val deferred = async(start = CoroutineStart.\(startMode)) {
                println(captured)
                captured
            }
            println(deferred.await())
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for capturing CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })
            """
        )

        let module = try #require(ctx.kir)
        let modes = try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_async_with_cont",
            legacyOperationPrefix: "kxmini_async", allowedLegacyOperations: ["kxmini_async_await"],
            in: module, interner: ctx.interner
        )
        #expect(
            modes == [expected],
            "Capturing CoroutineStart.\(startMode) must preserve start \(expected); got: \(modes)"
        )
    }
}

@Suite
struct CoroutineReachabilityTests {
    @Test
    func leanBridgeHandlesEmptyGraphAndSelfLoop() throws {
        #expect(try #require(LeanParser.reachableGraphNodeOrder([])) == [])
        #expect(try #require(LeanParser.reachableGraphNodeOrder([[0]])) == [0])
        #expect(LeanParser.reachableGraphNodeOrder([[1]]) == nil)
    }

    @Test
    func leanBridgeReturnsReachableBlocksInSourceOrderAcrossJoinAndLoop() throws {
        let successors = [[3, 1], [3], [2], [4, 4], [1]]
        let order = try #require(LeanParser.reachableGraphNodeOrder(successors))

        #expect(order == [0, 1, 3, 4])
    }

    @Test
    func resumeLabelsFollowSourceOrderAndSkipUnreachableBlocks() {
        let callee = StringInterner().intern("suspendPoint")
        let suspendPoint = KIRInstruction.call(callee: callee, arguments: [], result: nil, canThrow: false)
        let condition = KIRExprID(rawValue: 0)
        let expected = KIRExprID(rawValue: 1)
        let body: [KIRInstruction] = [
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            suspendPoint,
            .jump(40),
            .label(20),
            suspendPoint,
            .returnUnit,
            .label(30),
            suspendPoint,
            .jump(40),
            .label(40),
            suspendPoint,
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            .returnUnit,
        ]
        let states = CoroutineLoweringPass().buildSuspendStateBlocks(
            originalBody: body,
            suspendFunctionSymbols: [],
            suspendFunctionNames: [callee],
            runtimeSuspendCallNames: []
        )

        #expect(states.map(\.resumeLabel) == [0, 1, 2, 3, 4, 5, 6, 7])
        #expect(states.map { $0.instructions.map(\.sourceIndex) } == [[0], [1], [2], [6, 7], [8], [9, 10], [11], [12]])
    }
}

@Suite
struct CoroutineScopeAsyncLoweringTests {
    @Test(arguments: ["DEFAULT", "LAZY", "ATOMIC", "UNDISPATCHED"], [false, true])
    func sourceBuilderUsesReceiverContinuationAndTypedAwait(start: String, useArtifact: Bool) throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val scope = CoroutineScope(SupervisorJob())
            val captured = 41
            val deferred = scope.async(start = CoroutineStart.\(start)) { captured + 1 }
            val result: Int = deferred.await()
            println(result + 1)
            scope.cancel()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_scope_async_with_cont")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_launcher_arg_set")))
        #expect(!callees.contains(LoweringTestRuntime.name("coroutine_scope_launch")))
    }
    @Test(arguments: [false, true])
    func launchContextUsesReceiverContinuation(useArtifact: Bool) throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val context: CoroutineContext = CoroutineName("child")
            val captured = 41
            launch(context, CoroutineStart.LAZY) { println(captured + 1) }.join()
            this.launch(context) { println(this.coroutineContext.job.isActive) }.join()
            val block: suspend CoroutineScope.() -> Unit = { println(captured) }
            this.launch(context, block = block).join()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_scope_launch_context_with_cont")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_scope_launch_context")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_launcher_arg_set")))
        #expect(!callees.contains(LoweringTestRuntime.name("coroutine_scope_launch")))
    }

}

/// Source-backed `launch(start = CoroutineStart.X)` must pass X to the launch
/// bridge, preserving eager, lazy, atomic and undispatched start modes.
///
/// Lowering used to route *any* `CoroutineStart`-typed first argument to the
/// lazy launcher and never read the value, so `DEFAULT`, `ATOMIC` and
/// `UNDISPATCHED` all compiled to a body that did not start until something
/// joined it.
@Suite
struct CoroutineStartModeLoweringTests {
    /// Scan the whole module: the builder lives in the lowered runBlocking
    /// lambda, and its receiver requires the continuation-aware scope bridge.
    private func launcherStartModes(startMode: String) throws -> [Int64] {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val job = launch(start = CoroutineStart.\(startMode)) {
                println("body")
            }
            job.join()
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map(\.code))
            """
        )

        let module = try #require(ctx.kir)
        return try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_launch_context_with_cont", legacyOperationPrefix: "kxmini_launch",
            in: module, interner: ctx.interner
        )
    }

    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testStartModeSelectsItsRuntimeLauncher(startMode: String, expected: Int64) throws {
        let modes = try launcherStartModes(startMode: startMode)
        #expect(
            modes == [expected],
            "CoroutineStart.\(startMode) must reach exactly one launch builder with start \(expected); got: \(modes)"
        )
    }
}

@Suite
struct NestedWithContextLoweringTests {
    @Test(arguments: [false, true])
    func clonedBlockReferencesUseRuntimeEntryPoints(useArtifact: Bool) throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() {
            runBlocking {
                val prefix = "nested"
                println(withContext(Dispatchers.Default) {
                    withContext(Dispatchers.IO) { prefix }
                })
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let adapters = functions.filter {
            guard let operation = LoweringTestRuntime.operation(of: ctx.interner.resolve($0.name)),
                  operation.hasPrefix("suspend_") else { return false }
            let originalName = String(operation.dropFirst("suspend_".count))
            return LoweringTestRuntime.operation(of: originalName)?.hasPrefix("coroutine_block_adapter_") == true
        }
        #expect(!adapters.isEmpty)
        let callees = functions.flatMap { extractCallees(from: $0.body, interner: ctx.interner) }
        #expect(!callees.contains("withContext"))
        #expect(callees.contains(LoweringTestRuntime.name("with_context")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_launcher_arg_set")))
    }
}
