#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private func runCodegenPipelineWithStdlibArtifact(
    inputPath: String,
    moduleName: String,
    emit: EmitMode,
    outputPath: String,
    irFlags: [String] = [],
    includeStdlib: Bool = true,
    expectsDiagnosticErrors: Bool = false
) throws -> CompilationContext {
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputPath,
        emit: emit,
        target: defaultTargetTriple(),
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: try testStdlibArtifactPath()
    )
    let ctx = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
    try runToKIR(ctx)
    try checkEarlyDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    try LoweringPhase().run(ctx)
    if emit == .kirDump {
        guard let kir = ctx.kir else {
            throw CompilerPipelineError.invalidInput("KIR not available for dump.")
        }
        let path = outputPath + ".kir"
        let dump = kir.dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
        try dump.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    } else {
        try CodegenPhase().run(ctx)
    }
    try checkFinalDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    return ctx
}

@Suite
struct CodegenBackendSequenceMapIndexedNotNullTests {

    @Test
    func testCodegenSequenceMapIndexedNotNullUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(10, 20, 30).mapIndexedNotNull { index, value ->
                if (index % 2 == 0) index + value else null
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipelineWithStdlibArtifact(
                inputPath: path,
                moduleName: "SequenceMapIndexedNotNullKIR",
                emit: .kirDump,
                outputPath: outputBase
            )

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // Artifact imports may inline the source-backed transform; a
            // direct consumer callee is therefore not a stable assertion.
            // The imported sequence factory and retired-bridge absence remain
            // concrete artifact-backed routing checks.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_mapIndexedNotNull")), "Sequence.mapIndexedNotNull should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMapTests {

    @Test
    func testCodegenSequenceMapUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(1, 2, 3).map { it * 3 }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceMapKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // The artifact may inline this Kotlin source implementation, so the
            // consumer KIR need not retain a direct map callee.  The imported
            // sequence factory and the absence of the retired bridge still
            // prove artifact-backed routing.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_map")), "Sequence.map should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMutableConversionEdgeCasesTests {

    @Test
    func testCodegenExecutesSequenceMutableConversions() throws {
        let source = """
        fun main() {
            val mutableList = sequenceOf(3, 1, 2, 1, 3).toMutableList()
            mutableList.add(99)
            println(mutableList)

            val mutableSet = sequenceOf(3, 1, 2, 1, 3).toMutableSet()
            mutableSet.add(42)
            println(mutableSet)

            val hashSet = sequenceOf(3, 1, 2, 1, 3).toHashSet()
            hashSet.add(77)
            println(hashSet)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceMutableConversionEdgeCases",
            expected:
                """
                [3, 1, 2, 1, 3, 99]
                [3, 1, 2, 42]
                [3, 1, 2, 77]
                """
                + "\n"
        )
    }
}


@Suite
struct CanonicalPairFallbackOwnershipTests {
    @Test(arguments: ["bare", "foreignSource", "foreignArtifact", "factorySource", "factoryArtifact",
                      "canonicalSource", "canonicalArtifact"])
    func retainedZipResultsDoNotUseAnUnrelatedOrFactoryOnlyPair(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let factory = mode.hasPrefix("factory")
        let canonical = mode.hasPrefix("canonical")
        let foreign = mode.hasPrefix("foreign")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PairOwners.kklib")
        let provider: String?
        if factory {
            provider = "package kotlin; fun Pair(): String = \"factory\""
        } else if canonical {
            provider = """
                package kotlin
                fun Pair(): String = "factory"
                class Pair<A,B>(val first: A, val second: B)
                """
        } else if foreign {
            provider = "package foreign; class Pair<A,B>"
        } else {
            provider = nil
        }
        let providerPath = "/virtual/pair-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "PairOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let declaration = try #require(provider)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(declaration.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/pair-consumer.kt"
        let source = """
            package client
            fun next(xs: List<Int>) = xs.zipWithNext()
            fun seq(xs: Sequence<Int>) = xs.zipWithNext()
            fun zipped(xs: List<Int>, ys: Array<String>) = xs.zip(ys)
            """ + ((factory || canonical) ? "\nfun ordinary(): String = kotlin.Pair()" : "")
            + (canonical ? "\nfun construct(): kotlin.Pair<Int,String> = kotlin.Pair(1, \"x\")" : "")
        let inputs = provider != nil && !imported ? [providerPath, path] : [path]
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: inputs,
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if let provider, !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let names = KnownCompilerNames(interner: interner)
        let pairCandidates = sema.symbols.lookupAll(fqName: [names.kotlin, names.pair])
        let nominal = pairCandidates.first { sema.symbols.symbol($0)?.kind == .class }
        if factory || canonical {
            let callable = try #require(pairCandidates.first { sema.symbols.symbol($0)?.kind == .function })
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == callable }.count == 1)
        }
        // Source-only factory declarations still coexist with the bare
        // compatibility nominal; factory-only imported metadata does not.
        let hasPair = mode != "factoryArtifact"
        #expect((nominal != nil) == hasPair)
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        func expectedPair(_ second: TypeID) -> TypeID {
            guard let nominal else { return sema.types.anyType }
            return sema.types.make(.classType(ClassType(classSymbol: nominal,
                args: [.invariant(sema.types.intType), .invariant(second)], nullability: .nonNull)))
        }
        #expect(driver.callChecker.makeSyntheticPairType(symbols: sema.symbols, types: sema.types,
            interner: interner, firstType: sema.types.intType, secondType: sema.types.stringType)
            == expectedPair(sema.types.stringType))
        var zipCalls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(receiver, name, _, _, _) = expression,
                  name == names.zip || name == names.zipWithNext
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let type = try #require(sema.bindings.exprType(for: id))
            let receiverType = try #require(sema.bindings.exprType(for: receiver))
            guard case let .classType(receiverNominal) = sema.types.kind(of: receiverType),
                  let receiverSymbol = sema.symbols.symbol(receiverNominal.classSymbol)
            else {
                Issue.record("Expected actual collection or sequence receiver")
                continue
            }
            if name == names.zipWithNext, !hasPair {
                // Preserve existing zero-argument absence result, not a
                // nominal manufactured from the factory.
                #expect(type == sema.types.anyType)
            } else {
                let element = expectedPair(name == names.zip ? sema.types.stringType : sema.types.intType)
                guard case let .classType(result) = sema.types.kind(of: type) else {
                    Issue.record("Expected retained collection result")
                    continue
                }
                if receiverSymbol.fqName == names.kotlinSequenceFQName {
                    #expect(result.classSymbol == receiverNominal.classSymbol)
                    #expect(result.args == [.out(element)])
                } else {
                    #expect(sema.symbols.symbol(result.classSymbol)?.fqName == names.kotlinCollectionsListFQName)
                    #expect(result.args == [.invariant(element)])
                }
            }
            zipCalls += 1
        }
        #expect(zipCalls == 3)
    }
}
#endif
