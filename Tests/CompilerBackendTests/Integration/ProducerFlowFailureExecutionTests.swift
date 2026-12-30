import Foundation
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct ProducerFlowFailureExecutionTests {
    private var repository: URL {
        backendIntegrationRepositoryRoot(from: #filePath)
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kotlinx_coroutines_flow_producer_failures.\(suffix)"), encoding: .utf8)
    }

    @Test
    func producerFailuresAndCleanupMatchPublishedCoroutines() throws {
        try withDirectory { directory in
            let input = directory.appendingPathComponent("flow.kt").path
            let output = directory.appendingPathComponent("flow").path
            try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "ProducerFlowFailures", inputs: [input], outputPath: output, emit: .executable,
                target: defaultTargetTriple(), optLevel: .O0,
                stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
            )))
            try expectFixtureOutput(output)
        }
    }

    @Test
    func separateLibraryPreservesProducerFailureAndCapture() throws {
        try withDirectory { directory in
            let stdlib = try testStdlibArtifactPath()
            let level = try #require(OptimizationLevel(rawValue: 0))
            let source = try fixture("kt")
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
            let consumerMain = String(source[boundary.lowerBound...])
            try ("import producer.*\nimport kotlinx.coroutines.*\nimport kotlinx.coroutines.flow.*\nimport kotlinx.coroutines.channels.*\n"
                + consumerMain).write(toFile: consumer, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "FlowConsumer", inputs: [consumer], outputPath: output, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
            )))
            try expectFixtureOutput(output)
        }
    }

    private func expectFixtureOutput(_ output: String) throws {
        let result = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    private func withDirectory(_ body: (URL) throws -> Void) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }
}

@Suite
struct FlowFactoryNominalConstructionTests {
    @Test(arguments: [false, true])
    func factoryDoesNotBecomeFlowNominal(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("FlowFactory.kklib")
        let providerPath = "/virtual/flow-factory.kt"
        let consumerPath = "/virtual/flow-user.kt"
        let provider = """
            package kotlinx.coroutines.flow
            fun Flow(marker:String):String = marker
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "FlowFactory", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        func context(_ source: String) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [consumerPath] : [providerPath, consumerPath],
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        let good = context("""
            package probe
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.flow
            fun inferred() = flow { emit(1) }
            fun typed():Flow<String> = flow { emit("x") }
            fun nullable():Flow<String?> = flow { emit(null) }
            fun ordinaryFactory():String = Flow("ordinary")
            fun ordinaryFlow(flow:()->String):String = flow()
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let ast = try #require(good.ast)
        let flowName = ["kotlinx", "coroutines", "flow", "Flow"].map(good.interner.intern)
        let flow = try #require(sema.symbols.lookupNominal(fqName: flowName))
        #expect(sema.symbols.symbol(flow)?.kind == .interface)
        let factory = try #require(sema.symbols.lookupAll(fqName: flowName).first {
            sema.symbols.symbol($0)?.kind == .function &&
                sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.stringType]
        })
        var elements: [TypeArg] = []
        var factories = 0
        var localInvokes = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            if name == good.interner.intern("flow"), args.count == 1 {
                let result = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(nominal) = sema.types.kind(of: result) else {
                    Issue.record("Expected nominal Flow result")
                    continue
                }
                #expect(nominal.classSymbol == flow)
                #expect(nominal.nullability == .nonNull)
                elements.append(try #require(nominal.args.first))
            } else if sema.bindings.callBinding(for: id)?.chosenCallee == factory {
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                #expect(sema.bindings.callBinding(for: id)?.parameterMapping == [0: 0])
                factories += 1
            } else if name == good.interner.intern("flow"), args.isEmpty {
                guard case .localValue = sema.bindings.callableTarget(for: id) else {
                    Issue.record("Expected lexical callable value")
                    continue
                }
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                localInvokes += 1
            }
        }
        #expect(elements.count == 3)
        #expect(Set(elements) == [.invariant(sema.types.intType), .invariant(sema.types.stringType),
                                 .invariant(sema.types.makeNullable(sema.types.stringType))])
        #expect(factories == 1)
        #expect(localInvokes == 1)

        let bad = context("""
            package probe
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.flow
            fun wrong():Flow<Int> = flow<Int> { emit("wrong") }
            fun malformed() = flow { a -> emit(a) }
            """)
        try CompilerTestSupport.runSema(bad)
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
            == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473"])
    }
}
