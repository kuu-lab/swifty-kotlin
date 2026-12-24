import Foundation

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompiledCallableProvenanceTests {
    @Test(arguments: [false, true])
    func producerAndImportedCallableRecordsKeepIndependentBodyEvidence(compact: Bool) throws {
        let sourcePath = "/fixture/CallableOrigins.kt"
        let producer = makeCompilationContext(inputs: [sourcePath], includeStdlib: false, stdlibOnly: true)
        _ = producer.sourceManager.addFile(path: sourcePath, contents: Data("""
        package producer
        fun backed(x: Int): Int = x
        fun cold(x: Int): Int = x
        inline fun inlineBacked(x: Int): Int = x
        fun empty() {}
        val Unit: Unit = empty()
        fun expressionUnit(): Unit = Unit
        external fun bridge(x: Int): Int
        interface Contract { fun required(x: Int): Int }
        """.utf8), origin: .bundledStdlib)
        try runToKIR(producer)
        try #require(!producer.diagnostics.hasError, "Unexpected diagnostics: \(producer.errorDiagnostics)")
        let ast = try #require(producer.ast)
        let sema = try #require(producer.sema)
        let backed = try #require(producer.symbol("producer.backed"))
        let inline = try #require(producer.symbol("producer.inlineBacked"))
        let empty = try #require(producer.symbol("producer.empty"))
        let expressionUnit = try #require(producer.symbol("producer.expressionUnit"))
        let bridge = try #require(producer.symbol("producer.bridge"))
        let required = try #require(producer.symbol("producer.Contract.required"))
        let name = producer.interner.intern("stub")
        let stub = sema.symbols.define(
            kind: .function, name: name, fqName: [producer.interner.intern("producer"), name],
            declSite: nil, visibility: .public, flags: [.synthetic, .precomputedStdlibSynthetic]
        )
        sema.symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: sema.types.intType), for: stub)
        sema.symbols.setExternalLinkName("legacy_runtime_stub", for: stub)
        let kir = try #require(producer.kir)
        let emittedFunctions = Set(kir.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .function(function) = declaration,
                  !function.isInlineOnly, !function.body.isEmpty
            else { return nil }
            return function.symbol
        })
        let declaredOrigins = MetadataEncoder.callableBodyOrigins(ast: ast, sema: sema, emittedFunctions: emittedFunctions)
        #expect(declaredOrigins[backed] == .compiledSource)
        #expect(declaredOrigins[inline] == .compiledSource)
        #expect(declaredOrigins[empty] == .compiledSource)
        #expect(declaredOrigins[expressionUnit] == .compiledSource)
        #expect(declaredOrigins[bridge] == .noSourceBody)
        #expect(declaredOrigins[required] == .noSourceBody)
        #expect(declaredOrigins[stub] == .noSourceBody)
        #expect(MetadataEncoder.callableBodyOrigins(ast: ast, sema: sema, emittedFunctions: [backed])[inline] == nil)

        let encoder = MetadataEncoder()
        let linkerNames = [backed: "declared_backed", inline: "declared_inline", bridge: "runtime_bridge"]
        var records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Producer", interner: producer.interner,
            functionLinkNames: linkerNames, inlineFunctionSymbols: [inline], callableBodyOrigins: declaredOrigins,
            includeSynthetic: false, includePrecomputedStdlibSynthesis: true
        ).filter { $0.fqName == "producer" || $0.fqName.hasPrefix("producer.") }
        // V3 files predating body evidence and third-party libraries remain
        // unknown even when their link labels resemble a Kotlin body.
        records.append(MetadataRecord(
            kind: .function, mangledName: "_older", fqName: "producer.older",
            arity: 0, typeSignature: "F0<I>", externalLinkName: "kk_fn_older"
        ))
        let data = compact ? encoder.serializeCompactIndexed(records) : Data(encoder.serialize(records).utf8)
        let decoded = MetadataDecoder().decode(data)
        let decodedByName = Dictionary(uniqueKeysWithValues: decoded.map { ($0.fqName, $0) })
        #expect(decodedByName["producer.backed"]?.callableBodyOrigin == .compiledSource)
        #expect(decodedByName["producer.inlineBacked"]?.callableBodyOrigin == .compiledSource)
        #expect(decodedByName["producer.stub"]?.callableBodyOrigin == .noSourceBody)
        #expect(decodedByName["producer.older"]?.callableBodyOrigin == .unknown)

        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }
        let version = compact ? 2 : 1
        try """
        {"formatVersion":\(version),"moduleName":"Producer","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try data.write(to: directory.appendingPathComponent("metadata.bin"))
        try withTemporaryFile(contents: """
        fun backed(x: Int): Int = x + 1
        fun callBoth(): Int = backed(2) + producer.backed(2)
        """) { path in
            let context = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(context)
            try #require(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
            let importedSema = try #require(context.sema)
            let symbols = importedSema.symbols
            let cold = try #require(context.symbol("producer.cold"))
            if compact {
                #expect(symbols.functionSignatureIfKnown(for: cold) == nil)
                #expect(symbols.symbol(cold)?.flags.contains(.importedCompiledKotlinBody) == false)
            }
            // Asking for the evidence materializes the callable signature and
            // its body record without requiring new bits in the compact index.
            #expect(symbols.importedKotlinCallableBodyOrigin(for: cold) == .compiledSource)
            #expect(symbols.functionSignatureIfKnown(for: cold) != nil)
            for (fqName, expected) in [
                ("producer.backed", KotlinCallableBodyOrigin.compiledSource),
                ("producer.inlineBacked", .compiledSource),
                ("producer.empty", .compiledSource),
                ("producer.expressionUnit", .compiledSource),
                ("producer.bridge", .noSourceBody),
                ("producer.Contract.required", .noSourceBody),
                ("producer.stub", .noSourceBody),
                ("producer.older", .unknown),
                ("backed", .unknown),
            ] {
                let id = try #require(context.symbol(fqName))
                #expect(symbols.importedKotlinCallableBodyOrigin(for: id) == expected)
            }
            let compiled = try #require(context.symbol("producer.backed"))
            let abstract = try #require(context.symbol("producer.Contract.required"))
            let contract = try #require(context.symbol("producer.Contract"))
            let bridge = try #require(context.symbol("producer.bridge"))
            symbols.markImportedKotlinCallableBodyOrigin(.noSourceBody, for: compiled)
            symbols.markImportedKotlinCallableBodyOrigin(.compiledSource, for: bridge)
            #expect(symbols.importedKotlinCallableBodyOrigin(for: compiled) == .compiledSource)
            #expect(symbols.importedKotlinCallableBodyOrigin(for: bridge) == .noSourceBody)
            #expect(symbols.symbol(compiled)?.flags.contains([.synthetic, .importedLibrary]) == true)
            #expect(symbols.externalLinkName(for: compiled) == "declared_backed")
            #expect(symbols.parentSymbol(for: abstract) == contract)
            #expect(symbols.symbol(abstract)?.flags.contains(.abstractType) == true)
        }
    }
}
