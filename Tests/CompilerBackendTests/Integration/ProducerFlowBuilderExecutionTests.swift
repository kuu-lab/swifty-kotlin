import Foundation
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ProducerFlowBuilderExecutionTests {
    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }

    private func fixtureSource() throws -> String {
        try String(contentsOf: repository.appendingPathComponent(
            "Scripts/diff_cases/coroutines_flow_builder_inference.kt"), encoding: .utf8)
    }

    @Test
    func separateLibraryPreservesInferredTypesAndCapturedBuilder() throws {
        try withDirectory { directory in
            let stdlib = try testStdlibArtifactPath()
            let level = try #require(OptimizationLevel(rawValue: 0))
            let source = try fixtureSource()
            let boundary = try #require(source.range(of: "fun main() = runBlocking {"))
            let producer = directory.appendingPathComponent("producer.kt").path
            let library = directory.appendingPathComponent("FlowProducer").path
            try ("package producer\n" + String(source[..<boundary.lowerBound]))
                .write(toFile: producer, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "FlowProducer", inputs: [producer], outputPath: library, emit: .library,
                target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            )))
            let consumer = directory.appendingPathComponent("consumer.kt").path
            let output = directory.appendingPathComponent("consumer").path
            let consumerMain = String(source[boundary.lowerBound...]).replacingOccurrences(of: "fun main() = runBlocking {", with: """
            fun main() = runBlocking {
                val consumerSlot = buildSlot { put("consumer") }
                val typedSlot: Slot<String> = consumerSlot
                val consumerDerived = buildDerived { this.put(11) }
                val typedDerived: DerivedSlot<Int> = consumerDerived
                val consumerMember = buildMember { Marker().put("member-consumer") }
                val typedMember: MemberSink<String> = consumerMember
                println(typedSlot.items)
                println(typedDerived.items)
                println(typedMember.items)
            """)
            try ("import producer.*\nimport kotlinx.coroutines.*\nimport kotlinx.coroutines.flow.*\n"
                + consumerMain).write(toFile: consumer, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "FlowConsumer", inputs: [consumer], outputPath: output, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            )))
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == """
            [consumer]
            [11]
            [member-consumer]
            [1, 2]
            [1, 2]
            [text]
            [1, null]
            [1, mixed]
            [3]
            [4]
            [alias]
            [5]
            [13]
            [value:1, value:2]
            [6]
            [7]
            [generic]
            [10, 1]
            [10, 2]
            [slot]
            [8]
            [9]
            [member]

            """)
        }
    }

    @Test
    func userOverloadInCoroutinesPackageRunsWithRegularABI() throws {
        try withDirectory { directory in
            let stdlib = try testStdlibArtifactPath()
            let level = try #require(OptimizationLevel(rawValue: 0))
            let producer = directory.appendingPathComponent("custom.kt").path
            let library = directory.appendingPathComponent("CustomFlow").path
            try """
            package kotlinx.coroutines.flow
            class LocalSink<T>(var value: T) { fun put(value: T) { this.value = value } }
            fun <T> channelFlow(seed: T, block: LocalSink<T>.() -> Unit): T {
                val sink = LocalSink(seed)
                sink.block()
                return sink.value
            }
            """.write(toFile: producer, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "CustomFlow", inputs: [producer], outputPath: library, emit: .library,
                target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            )))
            let consumer = directory.appendingPathComponent("custom-consumer.kt").path
            let output = directory.appendingPathComponent("custom-consumer").path
            try """
            import kotlinx.coroutines.flow.channelFlow
            fun main() {
                val captured = 3
                println(channelFlow(7) { put(captured + 8) })
            }
            """.write(toFile: consumer, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "CustomFlowConsumer", inputs: [consumer],
                outputPath: output, emit: .executable, searchPaths: [library + ".kklib"],
                target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            )))
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "11\n")
        }
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }
}


@Suite
struct ProduceChannelConstructionTests {
    @Test(arguments: [false, true])
    func constructedChannelAlreadyProvidesInvariantReceiver(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Channel.kklib")
        let providerPath = "/virtual/channel-provider.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "ChannelProvider", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data("""
                package probe
                import kotlinx.coroutines.channels.Channel
                fun echo(value:Channel<Int>):Channel<Int> = value
                """.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        let consumerPath = "/virtual/channel-consumer.kt"
        let source = """
            package probe
            fun send(value:Any?) {}
            fun bottom():Nothing = null as Nothing
            fun empty() { val callback = {} }
            fun integer() { val callback = { send(1) } }
            fun nullable() { val callback = { send(null) } }
            fun bottomLambda() { val callback = { send(bottom()) } }
            fun mixed() { val callback = { send(1); send("x") } }
            """
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [consumerPath],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols
        let types = sema.types
        let interner = ctx.interner
        let channel = try #require(symbols.lookup(fqName: ["kotlinx", "coroutines", "channels", "Channel"].map(interner.intern)))
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        let scopes = TypeCheckScopeBuilder().buildFileScopes(ast: ast, sema: sema, interner: interner, sourceManager: ctx.sourceManager)
        func channelType(_ arg: TypeArg, _ nullability: Nullability = .nonNull) -> TypeID {
            types.make(.classType(ClassType(classSymbol: channel, args: [arg], nullability: nullability)))
        }
        let rows: [(TypeID, TypeID)] = [
            (channelType(.invariant(types.intType)), types.intType),
            (channelType(.out(types.stringType), .nullable), types.stringType),
            (channelType(.in(types.nullableAnyType)), types.nullableAnyType),
            (channelType(.star), types.anyType),
            (channelType(.invariant(types.nothingType)), types.nothingType),
            (channelType(.invariant(types.errorType)), types.errorType),
        ]
        var scanned = 0
        for (i, expression) in ast.arena.exprs.enumerated() {
            guard case .lambdaLiteral = expression else { continue }
            let id = ExprID(rawValue: Int32(i))
            let range = try #require(ast.arena.exprRange(id))
            guard ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
            let scope = try #require(scopes[range.start.file.rawValue])
            let inference = TypeInferenceContext(
                ast: ast, sema: sema, resolver: OverloadResolver(), dataFlow: DataFlowAnalyzer(),
                interner: interner, scope: scope, implicitReceiverType: nil, loopDepth: 0,
                loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
                flowState: DataFlowState(), currentFileID: range.start.file, enclosingClassSymbol: nil,
                visibilityChecker: VisibilityChecker(symbols: symbols, sourceManager: ctx.sourceManager, interner: interner),
                outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
                useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
            )
            let inferred = driver.callChecker.produceBuilderChannelType(lambdaExprID: id, expectedType: nil,
                ctx: inference, locals: LocalBindings(), sema: sema, interner: interner)
            guard case let .classType(nominal) = types.kind(of: inferred) else {
                Issue.record("Expected constructed channel receiver")
                continue
            }
            #expect(nominal.classSymbol == channel)
            #expect(nominal.nullability == .nonNull)
            #expect(nominal.args.count == 1)
            if case .invariant = nominal.args.first { } else { Issue.record("Expected invariant channel") }
            for (expected, element) in rows {
                let actual = driver.callChecker.produceBuilderChannelType(lambdaExprID: id, expectedType: expected,
                    ctx: inference, locals: LocalBindings(), sema: sema, interner: interner)
                #expect(actual == channelType(.invariant(element)))
            }
            scanned += 1
        }
        #expect(scanned == 5)
    }
}
