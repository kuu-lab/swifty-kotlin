import Foundation

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompiledCallableProvenanceTests {
    @Test
    func producerAndImportedCallableRecordsKeepIndependentBodyEvidence() throws {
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
        let data = encoder.serializeCompactIndexed(records)
        // Preserve direct decoder coverage for the legacy inner record
        // representation without building a second obsolete outer artifact.
        for encoded in [data, Data(encoder.serialize(records).utf8)] {
            let decoded = MetadataDecoder().decode(encoded)
            let decodedByName = Dictionary(uniqueKeysWithValues: decoded.map { ($0.fqName, $0) })
            #expect(decodedByName["producer.backed"]?.callableBodyOrigin == .compiledSource)
            #expect(decodedByName["producer.inlineBacked"]?.callableBodyOrigin == .compiledSource)
            #expect(decodedByName["producer.stub"]?.callableBodyOrigin == .noSourceBody)
            #expect(decodedByName["producer.older"]?.callableBodyOrigin == .unknown)
        }

        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }
        try """
        {"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"Producer","metadata":"metadata.bin"}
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
            #expect(symbols.functionSignatureIfKnown(for: cold) == nil)
            #expect(symbols.symbol(cold)?.flags.contains(.importedCompiledKotlinBody) == false)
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

@Suite
struct SourceReferenceVarargArtifactABITests {
    @Test(arguments: ["legacyReference", "legacyPrimitive", "legacyReified", "arrayReference", "arrayPrimitive", "arrayRuntimeReference", "arrayReified", "arrayRuntimeReified"])
    func storageCompatibilityAndReifiedArity(family: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let current = family.hasPrefix("array")
        let reified = family.hasSuffix("Reified")
        let runtimeBridge = family == "arrayRuntimeReference" || family == "arrayRuntimeReified"
        let primitive = family.hasSuffix("Primitive")
        let link = runtimeBridge ? "__kk_abi_test_reference" : "kk_fn_abi_probe"
        var manifest: [String: Any] = ["formatVersion": 2, "moduleName": "VarargABI", "metadata": "metadata.bin"]
        if current { manifest["sourceVarargStorageABI"] = "array-v1" }
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "_KK_abi_probe", fqName: "abi.probe", arity: 1,
            typeSignature: reified ? "F1<T0,Lkotlin_String;>" : primitive ? "F1<I,I>" : "F1<Lkotlin_String;,I>",
            callableTypeParameterSignatures: reified ? ["T0"] : [],
            valueParameterIsVararg: [!reified], valueParameterHasDefaultValues: [reified],
            valueParameterNames: ["values"], reifiedTypeParameterIndices: reified ? [0] : [],
            defaultStubExternalLinkName: reified ? "kk_fn_abi_probe_default" : nil,
            externalLinkName: link
        )
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed([record])
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let source = reified ? "import abi.probe\nfun explicit() = probe<String>(\"x\")\nfun omitted() = probe<String>()"
            : primitive ? "import abi.probe\nfun caller() = probe(1)" : "import abi.probe\nfun caller() = probe(\"x\")"
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            if !current {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0034" && $0.message.contains("rebuild") })
                #expect(ctx.symbol("abi.probe") == nil)
                return
            }
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let symbol = try #require(ctx.symbol("abi.probe"))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.valueParameterIsVararg == [!reified], "public metadata retains the declaration element and vararg flag")
            if reified {
                #expect(signature.returnType == sema.types.stringType, "Lkotlin_String; decodes String, never Short")
            } else {
                let expectedParamType = primitive ? sema.types.intType : sema.types.stringType
                #expect(signature.parameterTypes == [expectedParamType])
            }
            if reified {
                let module = try #require(ctx.kir)
                for (name, target) in [("explicit", link), ("omitted", "kk_fn_abi_probe_default")] {
                    let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                    let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                        guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
                        return ctx.interner.resolve(callee) == target || ctx.interner.resolve(callee) == (name == "omitted" ? "probe$default" : "probe") ? arguments : nil
                    }
                    try #require(calls.count == 1)
                    let expectedCount = 2 + (!runtimeBridge ? 1 : 0) + (name == "omitted" ? 1 : 0)
                    #expect(calls[0].count == expectedCount, "runtime class-only versus source class/component, mask stays last")
                    if name == "omitted" { #expect(module.arena.expr(try #require(calls[0].last)) == .intLiteral(1)) }
                }
                let stub = SyntheticSymbolScheme.defaultStubSymbol(for: symbol)
                let expectedStubParamCount = 3 + (!runtimeBridge ? 1 : 0)
                #expect(sema.symbols.functionSignature(for: stub)?.parameterTypes.count == expectedStubParamCount)
            }
        }
    }

    @Test(arguments: ["missing", "null", "wrong", "number", "current"])
    func sourceABIMarkerIsValidatedAtManifestAdmission(marker: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var manifest: [String: Any] = ["formatVersion": 2, "moduleName": "ArrayABI", "metadata": "metadata.bin"]
        switch marker {
        case "null": manifest["sourceVarargStorageABI"] = NSNull()
        case "wrong": manifest["sourceVarargStorageABI"] = "array-v2"
        case "number": manifest["sourceVarargStorageABI"] = 1
        case "current": manifest["sourceVarargStorageABI"] = "array-v1"
        default: break
        }
        try JSONSerialization.data(withJSONObject: manifest).write(to: directory.appendingPathComponent("manifest.json"))
        try MetadataEncoder().serializeCompactIndexed([]).write(to: directory.appendingPathComponent("metadata.bin"))
        let diagnostics = DiagnosticEngine()
        let info = DataFlowSemaPhase().resolveLibraryManifestInfo(
            libraryDir: directory.path, currentTarget: TargetTriple.hostDefault(), diagnostics: diagnostics
        )
        #expect(info.isValid == (marker == "current"))
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-LIB-0034" && $0.message.contains("rebuild")
        } == (marker != "current"))
    }

    @Test(arguments: [false, true], [1, 2])
    func inlineArtifactRetainsEveryRawHiddenSlotAndPackedValueType(hasVararg: Bool, reifiedCount: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        let inline = directory.appendingPathComponent("inline-kir")
        try FileManager.default.createDirectory(at: inline, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest: [String: Any] = ["formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "InlineArrayABI", "metadata": "metadata.bin", "inlineKIRDir": "inline-kir"]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "InlineTokens", fqName: "abi.inlineTokens", arity: hasVararg ? 1 : 0, isInline: true,
            typeSignature: hasVararg ? "F1<Lkotlin_String;,U>" : "F0<U>",
            callableTypeParameterSignatures: (0..<reifiedCount).map { "T\($0)" },
            valueParameterIsVararg: hasVararg ? [true] : [],
            reifiedTypeParameterIndices: Set(0..<reifiedCount), externalLinkName: "kk_fn_abi_inlineTokens"
        )
        // The isolated artifact must supply its physical storage dependency.
        let arrayRecord = MetadataRecord(kind: .class, mangledName: "Array", fqName: "kotlin.Array",
                                         nominalTypeParameters: "T9000:i")
        try MetadataEncoder().serializeCompactIndexed([arrayRecord, record]).write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let hidden = reifiedCount * 2
        let count = hidden + (hasVararg ? 1 : 0)
        let parameterSymbols = (0..<count).map { String(100 + $0) }.joined(separator: ",")
        let artifact = "version=2\nparams=\(count)\nparamSymbols=\(parameterSymbols)\nbody:\nreturnUnit\n"
        try artifact.write(to: inline.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: record.mangledName)), atomically: true, encoding: .utf8)
        let arguments = reifiedCount == 1 ? "String" : "String, Int"
        let values = hasVararg ? "\"x\"" : ""
        try withTemporaryFile(contents: "import abi.inlineTokens\nfun caller() { inlineTokens<\(arguments)>(\(values)) }") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let symbol = try #require(ctx.symbol("abi.inlineTokens"))
            // Compact inline bodies intentionally stay pending through Sema;
            // consume the actual KIR call before inspecting its imported body.
            #expect(sema.importedInlineFunctions.pendingBodySymbols.contains(symbol))
            #expect(sema.importedInlineFunctions.descriptors[symbol] == nil)
            try BuildKIRPhase().run(ctx)
            let kir = try #require(ctx.kir)
            let demand = try #require(sema.resolveDemandedImportedInlineBodies)
            demand(kir)
            #expect(!sema.importedInlineFunctions.pendingBodySymbols.contains(symbol))
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let function = try #require(sema.importedInlineFunctions.function(for: symbol, arena: kir.arena))
            #expect(function.params.count == count)
            #expect(function.params.suffix(hidden).allSatisfy { $0.type == sema.types.intType }, "every class/component descriptor stays a raw word")
            if hasVararg {
                guard case let .classType(array) = sema.types.kind(of: function.params[0].type) else {
                    Issue.record("new source reference-vararg body parameter must be Array storage")
                    return
                }
                #expect(sema.symbols.symbol(array.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
            }
        }
    }


    @Test(arguments: [false, true], ["reference", "twoReified", "arrayPrimitive"])
    func inlineDefaultStubKeepsLeadingPackedValuesAndExplicitHiddenWords(memberExtension: Bool, family: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        let inline = directory.appendingPathComponent("inline-kir")
        try FileManager.default.createDirectory(at: inline, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let primitive = family.hasSuffix("Primitive")
        let reifiedCount = family == "twoReified" ? 2 : 0
        let manifest: [String: Any] = ["formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "DefaultArrayABI", "metadata": "metadata.bin", "inlineKIRDir": "inline-kir"]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let name = memberExtension ? "abi.Host.words" : "abi.words"
        let defaultLink = "kk_fn_abi_words_default"
        let record = MetadataRecord(
            kind: .function, mangledName: "DefaultWords", fqName: name, arity: 1, isInline: true,
            isMemberExtension: memberExtension, receiverOwnerFQName: memberExtension ? "kotlin.String" : nil,
            typeSignature: memberExtension
                ? (primitive ? "F1<RLkotlin_String;,I,U>" : "F1<RLkotlin_String;,Lkotlin_String;,U>")
                : (primitive ? "F1<I,U>" : "F1<Lkotlin_String;,U>"),
            callableTypeParameterSignatures: (0..<reifiedCount).map { "T\($0)" },
            valueParameterIsVararg: [true], valueParameterHasDefaultValues: [true],
            reifiedTypeParameterIndices: Set(0..<reifiedCount),
            defaultStubExternalLinkName: defaultLink, externalLinkName: "kk_fn_abi_words"
        )
        // Include the dependency even though this fixture omits the bundled stdlib.
        let arrayRecord = MetadataRecord(kind: .class, mangledName: primitive ? "IntArray" : "Array",
                                         fqName: primitive ? "kotlin.IntArray" : "kotlin.Array",
                                         nominalTypeParameters: primitive ? nil : "T9000:i")
        var records = [arrayRecord, record]
        if memberExtension { records.insert(MetadataRecord(kind: .class, mangledName: "Host", fqName: "abi.Host"), at: 0) }
        try MetadataEncoder().serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let leading = memberExtension ? 2 : 0
        let hiddenAndMask = reifiedCount * 2 + 1
        let count = leading + 1 + hiddenAndMask
        let parameterSymbols = (0..<count).map { String(200 + $0) }.joined(separator: ",")
        let artifact = "version=2\nparams=\(count)\nparamSymbols=\(parameterSymbols)\nbody:\nreturnUnit\n"
        try artifact.write(to: inline.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: defaultLink)), atomically: true, encoding: .utf8)
        try withTemporaryFile(contents: "fun caller() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let symbol = try #require(sema.symbols.lookup(fqName: name.split(separator: ".").map { ctx.interner.intern(String($0)) }))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            if memberExtension { try #require(signature.receiverType != nil, "Fixture must encode its extension receiver") }
            let stub = SyntheticSymbolScheme.defaultStubSymbol(for: symbol)
            let stubSignature = try #require(sema.symbols.functionSignature(for: stub))
            let function = try #require(sema.importedInlineFunctions.function(for: stub, arena: KIRArena()))
            #expect(function.params.count == count)
            #expect(function.params.suffix(hiddenAndMask).allSatisfy { $0.type == sema.types.intType })
            if memberExtension {
                #expect(stubSignature.receiverType == nil)
                #expect(function.params[0].type == stubSignature.parameterTypes[0], "leading dispatch receiver retains its class type")
                #expect(function.params[1].type == signature.receiverType, "leading extension receiver retains its type")
            }
            guard case let .classType(array) = sema.types.kind(of: function.params[leading].type) else {
                Issue.record("default inline body vararg must retain physical array storage")
                return
            }
            let expectedArrayName = primitive ? "IntArray" : "Array"
            #expect(sema.symbols.symbol(array.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", expectedArrayName])
        }
    }

}
