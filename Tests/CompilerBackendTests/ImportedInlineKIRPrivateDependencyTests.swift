@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImportedInlineKIRPrivateDependencyTests {
    @Test
    func metadataKeepsContextSupertypeArgumentsAndValueClassDependencies() {
        let (sema, symbols, types, interner) = makeSemaModule()
        func nominal(_ name: String, flags: SymbolFlags = []) -> SymbolID {
            symbols.define(kind: .class, name: interner.intern(name), fqName: [interner.intern(name)],
                           declSite: nil, visibility: .private, flags: flags)
        }
        func type(_ symbol: SymbolID) -> TypeID { types.make(.classType(ClassType(classSymbol: symbol))) }
        let context = nominal("ContextOnly")
        let base = nominal("Base")
        let argument = nominal("SupertypeArgument")
        let derived = nominal("Derived")
        let underlying = nominal("UnderlyingOnly")
        let wrapper = nominal("Wrapper", flags: [.valueType])
        let unused = nominal("Unused")
        symbols.setDirectSupertypes([base], for: derived)
        types.setNominalSupertypeTypeArgs([.invariant(type(argument))], for: derived, supertype: base)
        symbols.setValueClassUnderlyingType(type(underlying), for: wrapper)
        let helper = symbols.define(kind: .function, name: interner.intern("helper"),
                                    fqName: [interner.intern("helper")], declSite: nil, visibility: .private, flags: [])
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: type(wrapper), contextReceiverTypes: [type(context)],
            parameterTypes: [], returnType: type(derived)
        ), for: helper)
        let arena = KIRArena()
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: -999_999), name: interner.intern("public$default"),
            params: [], returnType: types.unitType,
            body: [.call(symbol: helper, callee: interner.intern("helper"), arguments: [],
                         result: nil, canThrow: false)],
            isSuspend: false, isInline: true
        )))
        let required = InlineMetadataDependencies.collect(module: KIRModule(files: [], arena: arena), sema: sema)
        let records = MetadataEncoder().buildRecords(
            symbols: symbols, types: types, moduleName: "DependencyMetadata", interner: interner,
            functionLinkNames: [:], requiredNonPublicSymbols: required
        )
        for symbol in [context, base, argument, derived, underlying, wrapper, helper] {
            let name = symbols.symbol(symbol)?.fqName.map(interner.resolve).joined(separator: ".")
            #expect(records.contains { $0.fqName == name && $0.visibility == .private })
        }
        #expect(!records.contains { $0.fqName == interner.resolve(symbols.symbol(unused)!.name) })
    }

    @Test
    func inlineDependencyRootsUseTheEarliestAvailableBody() throws {
        let (sema, _, types, interner) = makeSemaModule()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)

        func reference(_ rawValue: Int32) -> KIRInstruction {
            .call(symbol: SymbolID(rawValue: rawValue), callee: interner.intern("target"),
                  arguments: [], result: nil, canThrow: false)
        }

        for (index, isInline) in [true, true, true, true, false].enumerated() {
            let symbol = SymbolID(rawValue: Int32(-100 - index))
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern("body"), params: [], returnType: types.unitType,
                body: [reference(Int32(-10 - index))], isSuspend: false, isInline: isInline
            )))
            switch index {
            case 0:
                module.inlineBodiesBeforeFinallyLowering[symbol] = [reference(-20)]
                module.inlineBodiesBeforeCoroutineLowering[symbol] = [reference(-21)]
            case 1:
                module.inlineBodiesBeforeCoroutineLowering[symbol] = [reference(-22)]
            case 3:
                module.inlineBodiesBeforeFinallyLowering[symbol] = []
                module.inlineBodiesBeforeCoroutineLowering[symbol] = [reference(-23)]
            case 4:
                module.inlineBodiesBeforeFinallyLowering[symbol] = [reference(-24)]
            default:
                break
            }
        }

        #expect(InlineMetadataDependencies.collect(module: module, sema: sema) ==
            Set([SymbolID(rawValue: -20), SymbolID(rawValue: -22), SymbolID(rawValue: -12)]))

        let functions = module.inlineArtifactFunctionsBySymbol()
        #expect(functions.count == 5)
        let first = try #require(functions[SymbolID(rawValue: -100)])
        let second = try #require(functions[SymbolID(rawValue: -101)])
        let ordinary = try #require(functions[SymbolID(rawValue: -102)])
        let empty = try #require(functions[SymbolID(rawValue: -103)])
        #expect(module.inlineArtifactBody(for: first) == [reference(-20)])
        #expect(module.inlineArtifactBody(for: second) == [reference(-22)])
        #expect(module.inlineArtifactBody(for: ordinary) == [reference(-12)])
        #expect(module.inlineArtifactBody(for: empty).isEmpty)

        var replacement = ordinary
        replacement.replaceBody([reference(-99)], locations: [nil])
        _ = arena.appendDecl(.function(replacement))
        #expect(module.inlineArtifactFunctionsBySymbol()[ordinary.symbol]?.body == [reference(-99)])
        #expect(functions[ordinary.symbol]?.body == [reference(-12)])
    }

    @Test
    func recursiveTypeParameterBoundsKeepTransitivePrivateMetadata() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        func define(_ name: String, kind: SymbolKind) -> SymbolID {
            let name = interner.intern(name)
            return symbols.define(kind: kind, name: name, fqName: [name], declSite: nil, visibility: .private, flags: [])
        }

        let helper = define("helper", kind: .function)
        let owner = define("Owner", kind: .class)
        let nominalParameter = define("T", kind: .typeParameter)
        let functionParameter = define("U", kind: .typeParameter)
        let leaf = define("Leaf", kind: .class)
        let unused = define("Unused", kind: .class)

        let nominalParameterType = types.make(.typeParam(TypeParamType(symbol: nominalParameter)))
        let functionParameterType = types.make(.typeParam(TypeParamType(symbol: functionParameter)))
        let ownerOfParameter = types.make(.classType(ClassType(
            classSymbol: owner, args: [.out(nominalParameterType)]
        )))
        let leafType = types.make(.classType(ClassType(classSymbol: leaf)))

        types.setNominalTypeParameterSymbols([nominalParameter], for: owner)
        symbols.setParentSymbol(owner, for: nominalParameter)
        symbols.setParentSymbol(helper, for: functionParameter)
        symbols.setTypeParameterUpperBounds([ownerOfParameter, leafType], for: nominalParameter)
        symbols.setTypeParameterUpperBounds([ownerOfParameter], for: functionParameter)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [], returnType: functionParameterType, typeParameterSymbols: [functionParameter]
        ), for: helper)

        let arena = KIRArena()
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: -100), name: interner.intern("inlineRoot"), params: [],
            returnType: types.unitType,
            body: [.call(symbol: helper, callee: interner.intern("helper"), arguments: [],
                         result: nil, canThrow: false)],
            isSuspend: false, isInline: true
        )))
        let required = InlineMetadataDependencies.collect(module: KIRModule(files: [], arena: arena), sema: sema)
        #expect(required == Set([helper, owner, nominalParameter, functionParameter, leaf]))

        let records = MetadataEncoder().buildRecords(
            symbols: symbols, types: types, moduleName: "RecursiveInlineDependencies", interner: interner,
            functionLinkNames: [:], requiredNonPublicSymbols: required
        )
        for symbol in [helper, owner, leaf] {
            let name = interner.resolve(try #require(symbols.symbol(symbol)).name)
            #expect(records.contains { $0.fqName == name && $0.visibility == .private })
        }
        let unusedName = interner.resolve(try #require(symbols.symbol(unused)).name)
        #expect(!records.contains { $0.fqName == unusedName })
    }

    @Test
    func emittedKlibKeepsOnlyReachableInternalDependencies() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let librarySource = directory.appendingPathComponent("Library.kt")
        try """
        package inlinefixture

        @PublishedApi internal fun seed(): Int = 17
        @PublishedApi internal fun unused(): Int = 0
        inline fun answer(value: () -> Int): Int = seed() + value()
        """.write(to: librarySource, atomically: true, encoding: .utf8)
        let libraryBase = directory.appendingPathComponent("InlineFixture")
        let driver = makeTestDriver()
        try assertCompilationSucceeded(driver.runForTesting(options: CompilerOptions(
            moduleName: "InlineFixture", inputs: [librarySource.path], outputPath: libraryBase.path,
            emit: .library, target: .wasmWASI, includeStdlib: false, allowDefaultStdlibLibrary: false
        )))

        let library = libraryBase.appendingPathExtension("kklib")
        let data = try Data(contentsOf: library.appendingPathComponent("metadata.bin"))
        let metadata = try #require(IndexedMetadataFile(data: data))
        let records = metadata.entries.map(\.record)
        let seed = try #require(records.first { $0.fqName == "inlinefixture.seed" })
        #expect(seed.visibility == .internal)
        #expect(!records.contains { $0.fqName == "inlinefixture.unused" })
        let answer = try #require(records.first { $0.fqName == "inlinefixture.answer" })
        let inlineBody = library.appendingPathComponent("inline-kir")
            .appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: answer.mangledName))
        let bodyBytes = try Data(contentsOf: inlineBody)
        let body = try #require(String(data: bodyBytes, encoding: .utf8))
        let answerName = Data("answer".utf8).base64EncodedString()
        #expect(body.hasPrefix("version=2\nnameB64=\(answerName)\n"))
        #expect(body.contains("\nbody:\n"))
        let seedName = Data("inlinefixture.seed".utf8).base64EncodedString()
        #expect(body.contains(" symbolFQNameB64=\(seedName)"))
        let seedLinkName = try #require(seed.externalLinkName)
        let seedLink = Data(seedLinkName.utf8).base64EncodedString()
        #expect(body.split(separator: "\n").contains { line in
            line.hasPrefix("call ") && line.contains(" linkB64=\(seedLink) symbolFQNameB64=\(seedName)")
        })
        #expect(Data(body.utf8) == bodyBytes)

        // Even when the payload files exist, an unpublished (or interrupted)
        // library must never be admitted by the consumer without its manifest.
        let manifest = library.appendingPathComponent("manifest.json")
        let unpublishedManifest = directory.appendingPathComponent("unpublished.json")
        try FileManager.default.moveItem(at: manifest, to: unpublishedManifest)
        let diagnostics = DiagnosticEngine()
        let unpublished = DataFlowSemaPhase().resolveLibraryManifestInfo(
            libraryDir: library.path, currentTarget: .wasmWASI, diagnostics: diagnostics
        )
        #expect(!unpublished.isValid)
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0015" })
        try FileManager.default.moveItem(at: unpublishedManifest, to: manifest)

        let consumerSource = directory.appendingPathComponent("Main.kt")
        try """
        import inlinefixture.answer

        fun main() { val result = answer { 25 } }
        """.write(to: consumerSource, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("main.wasm")
        try assertCompilationSucceeded(driver.runForTesting(options: CompilerOptions(
            moduleName: "InlineConsumer", inputs: [consumerSource.path], outputPath: output.path,
            emit: .executable, searchPaths: [library.path], target: .wasmWASI,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )))
        let wasm = try Data(contentsOf: output)
        #expect(wasm.starts(with: [0x00, 0x61, 0x73, 0x6D]))
    }

    @Test
    func defaultGlobalAndPrivateNominalDependenciesRemainImplementationDetails() throws {
        let producer = """
        package dependencies
        private open class Base(val text: String)
        private class Hidden(text: String) : Base(text)
        private fun hiddenSeed(): Hidden = Hidden("hidden")
        private var counter: Int = 1
        @PublishedApi internal fun labelSeed(): String = "default"
        fun usesHidden(action: () -> Unit): String { action(); return hiddenSeed().text }
        inline fun usesDefault(label: String = labelSeed(), action: () -> Unit): String {
            action()
            return label
        }
        fun usesGlobal(action: () -> Int): Int { counter += action(); return counter }
        """
        try withCompiledLibrary(source: producer, moduleName: "InlineDependencies") { libraryPath in
            let data = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
            let metadata = try #require(IndexedMetadataFile(data: data))
            for name in ["Base", "Hidden", "hiddenSeed", "counter", "labelSeed"] {
                let record = try #require(metadata.entries.first { $0.record.fqName == "dependencies.\(name)" }?.record)
                #expect(record.visibility == (name == "labelSeed" ? .internal : .private))
            }
            try withTemporaryFile(contents: """
            import dependencies.*
            fun main() {
                var calls = 0
                println(usesHidden { calls++ })
                println(usesDefault { calls++ })
                println(usesGlobal { calls++; 2 })
                println(usesGlobal { calls++; 4 })
                println(calls)
            }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "hidden\ndefault\n3\n7\n4\n")
            }
            for access in ["Hidden(\"x\")", "hiddenSeed()", "counter", "labelSeed()"] {
                try withTemporaryFile(contents: """
                import dependencies.*
                fun invalid() { println(\(access)) }
                """) { path in
                    let context = makeCompilationContext(inputs: [path], searchPaths: [libraryPath], includeStdlib: true)
                    try runSema(context)
                    #expect(context.diagnostics.hasError, "Implementation dependencies must remain inaccessible")
                }
            }
        }
    }

    @Test
    func privateStringReturningHelperKeepsItsABIAndVisibility() throws {
        let producer = """
        package privateabi
        private fun render(value: Any?): String = when (value) {
            null -> "null"
            is Int -> "Int:" + value
            is Unit -> "Unit"
            else -> "other"
        }
        private fun unused(): Int = 99
        fun exposed(action: () -> Int): String = render(action())
        fun exposedUnit(action: () -> Unit): String = render(action())
        """
        try withCompiledLibrary(source: producer, moduleName: "PrivateInlineDependency") { libraryPath in
            let data = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
            let metadata = try #require(IndexedMetadataFile(data: data))
            let helper = try #require(metadata.entries.first { $0.record.fqName == "privateabi.render" }?.record)
            #expect(helper.visibility == .private)
            #expect(!metadata.entries.contains { $0.record.fqName == "privateabi.unused" })
            try withTemporaryFile(contents: """
            import privateabi.exposed
            import privateabi.exposedUnit
            fun main() {
                var calls = 0
                println(exposed { calls++; 0 })
                println(exposedUnit { calls++ })
                println(calls)
            }
            """) { path in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let context = makeCompilationContext(
                    inputs: [path], emit: .executable, outputPath: output, searchPaths: [libraryPath], includeStdlib: true
                )
                try runToLowering(context)
                try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "Int:0\nUnit\n2\n")
            }
            try withTemporaryFile(contents: """
            import privateabi.render
            fun invalid(): String = render(0)
            """) { path in
                let context = makeCompilationContext(inputs: [path], searchPaths: [libraryPath], includeStdlib: true)
                try runSema(context)
                #expect(context.diagnostics.hasError, "The helper must remain inaccessible to source consumers")
            }
        }
    }
}
