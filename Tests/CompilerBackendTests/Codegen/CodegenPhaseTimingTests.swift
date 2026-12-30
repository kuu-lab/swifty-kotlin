#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenPhaseTimingTests {
    @Test
    func libraryLinkageSelectionKeepsBothBundledOriginsForConsumersOnly() {
        let sourceManager = SourceManager()
        let bundled = sourceManager.addFile(path: "bundled.kt", contents: Data(), origin: .bundledStdlib)
        let residual = sourceManager.addFile(path: "residual.kt", contents: Data(), origin: .residualStdlib)
        let user = sourceManager.addFile(path: "user.kt", contents: Data())
        let symbols = SymbolTable()
        let interner = StringInterner()
        func define(_ name: String, file: FileID?) -> SymbolID {
            let id = interner.intern(name)
            let site = file.map { file in
                let location = SourceLocation(file: file, offset: 0)
                return SourceRange(start: location, end: location)
            }
            return symbols.define(
                kind: .function, name: id, fqName: [id], declSite: site, visibility: .public
            )
        }
        let bundledSymbol = define("bundled", file: bundled)
        let residualSymbol = define("residual", file: residual)
        _ = define("user", file: user)
        _ = define("imported", file: nil)
        #expect(CodegenPhase.libraryLinkOnceODRSymbols(
            stdlibOnly: false, sourceManager: sourceManager, symbols: symbols
        ) == [bundledSymbol, residualSymbol])
        #expect(CodegenPhase.libraryLinkOnceODRSymbols(
            stdlibOnly: true, sourceManager: sourceManager, symbols: symbols
        ).isEmpty)
        #expect(CodegenPhase.libraryLinkOnceODRSymbols(
            stdlibOnly: false, sourceManager: sourceManager, symbols: nil
        ).isEmpty)
    }

    @Test
    func inlineArtifactReferenceSetPreservesExistingInstructionUseRules() {
        let ids = (0..<14).map { KIRExprID(rawValue: Int32($0)) }
        let name = StringInterner().intern("callee")
        let symbol = SymbolID(rawValue: 1)
        let body: [KIRInstruction] = [
            .constValue(result: ids[0], value: .symbolRef(symbol)),
            .constValue(result: ids[1], value: .symbolRef(symbol)),
            .binary(op: .add, lhs: ids[0], rhs: ids[2], result: ids[3]),
            .unary(op: .not, operand: ids[4], result: ids[5]),
            .call(callee: name, arguments: [ids[0], ids[6]], result: ids[7], canThrow: false),
            .virtualCall(callee: name, receiver: ids[8], arguments: [ids[9], ids[6]],
                         result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
            .copy(from: ids[10], to: ids[11]),
            .nonLocalReturn(nil),
            .nonLocalReturn(ids[12]),
            .returnValue(ids[13]),
        ]

        let expected: Set<KIRExprID> = [ids[0], ids[2], ids[4], ids[6], ids[8], ids[9],
                                       ids[10], ids[11], ids[12], ids[13]]
        #expect(CodegenPhase.inlineReferencedExpressions(in: body) == expected)
        #expect(CodegenPhase.inlineReferencedExpressions(in: []).isEmpty)
    }

    @Test(arguments: [false, true])
    func runtimeProjectionPreservesSerializedMetadata(includeNonPublic: Bool) throws {
        let source = """
        interface Named { fun value(): Int }
        open class Base(val n: Int)
        class Child(n: Int): Base(n), Named { override fun value(): Int = n }
        data class Pair<T>(val first: T, var second: Int)
        sealed class Event
        class Changed: Event()
        @kotlin.jvm.JvmInline value class Count(val value: Int)
        inline fun identity(x: Int): Int = x
        suspend fun suspended(x: Int): Int = x
        fun Int.extension(y: Int): Int = this + y
        internal class Hidden
        private fun secret(): Int = 9
        enum class Mode { FIRST, SECOND }
        object Singleton { val value: Int = 1 }
        annotation class Mark
        @Mark class Marked
        fun overloaded(x: Int): Int = x
        fun overloaded(x: String): String = x
        """
        let enumHeader = "package kotlin\nabstract class Enum<T : Enum<T>> protected constructor(name: String, ordinal: Int)"
        try withTemporaryFile(contents: source) { path in
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "ProjectionProbe", inputs: [path], outputPath: "unused",
                    emit: .llvmIR, target: TargetTriple.hostDefault(), includeStdlib: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(
                path: "__bundled_projection_Enum.kt", contents: Data(enumHeader.utf8), origin: .bundledStdlib
            )
            _ = ctx.sourceManager.addFile(
                path: "__bundled_projection_JvmInline.kt",
                contents: Data("package kotlin.jvm\nannotation class JvmInline".utf8),
                origin: .bundledStdlib
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let inlineSymbols = Set(kir.arena.declarations.compactMap { declaration -> SymbolID? in
                guard case let .function(function) = declaration, function.isInline else { return nil }
                return function.symbol
            })
            let encoder = MetadataEncoder()
            let projected = encoder.buildRecords(
                symbols: sema.symbols, types: sema.types, moduleName: "ProjectionProbe",
                interner: ctx.interner, functionLinkNames: [:], inlineFunctionSymbols: inlineSymbols,
                includeNonPublic: includeNonPublic, runtimeReflectionOnly: true
            )
            let full = encoder.buildRecords(
                symbols: sema.symbols, types: sema.types, moduleName: "ProjectionProbe",
                interner: ctx.interner, functionLinkNames: [:], inlineFunctionSymbols: inlineSymbols,
                includeNonPublic: includeNonPublic
            )
            #expect(full.count == projected.count)
            #expect(RuntimeReflectionMetadataEmitter.serialize(full) == RuntimeReflectionMetadataEmitter.serialize(projected))
            #expect(full.contains { $0.fqName == "identity" && $0.isInline && $0.typeSignature != nil && !$0.mangledName.isEmpty })
            #expect(projected.contains { $0.fqName == "suspended" && $0.isSuspend && $0.arity == 1 })
            #expect(projected.contains { $0.fqName == "Pair" && $0.isDataClass && $0.declaredFieldCount != nil })
            #expect(projected.contains { $0.fqName == "Event" && $0.isSealedClass })
            #expect(projected.contains { $0.fqName == "Count" && $0.isValueClass })
            #expect(projected.contains { $0.fqName == "Mode" && $0.kind == .enumClass })
            #expect(projected.contains { $0.fqName == "Singleton" && $0.kind == .object })
            #expect(projected.contains { $0.fqName == "Mark" && $0.kind == .annotationClass })
            #expect(projected.filter { $0.fqName == "overloaded" }.count == 2)
            #expect(projected.contains { $0.fqName == "Child" && $0.superFQName?.contains("Base") == true })
            #expect(projected.contains { $0.fqName == "Hidden" } == includeNonPublic)
            #expect(projected.contains { $0.fqName == "secret" } == includeNonPublic)
        }
    }

    @Test(arguments: ["object", "llvmIR", "executable", "library"], [false, true])
    func functionLinkInfoOmitsOnlyUnusedNonlazyNames(modeName: String, lazy: Bool) throws {
        let mode = try #require(EmitMode(rawValue: modeName))
        let source = "inline fun identity(x: Int): Int = x\nfun main(): Int = identity(42)"
        try withTemporaryFile(contents: source) { path in
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LinkInfoProbe", inputs: [path], outputPath: "unused",
                    emit: mode, target: TargetTriple.hostDefault(), includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
            let kir = try #require(ctx.kir)
            let symbols = try #require(ctx.sema?.symbols)
            let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function
            }
            #expect(!functions.isEmpty)
            let orderedNames = functions.map { function in
                (function.symbol, CodegenSymbolSupport.cFunctionSymbol(
                    for: function, interner: ctx.interner, moduleName: ctx.options.moduleName, symbols: symbols
                ))
            }
            let expectedNames = Dictionary(orderedNames, uniquingKeysWith: { _, last in last })
            var loaded: Set<SymbolID> = []
            if lazy { symbols.setLazyImportedMetadataLoader { loaded.insert($0) } }
            let result = CodegenPhase().makeFunctionLinkInfo(
                module: kir, ctx: ctx, fileFacadeNamesByFileID: [:]
            )
            let includeLinks = mode == .library || lazy
            #expect(result.functionLinkNamesBySymbol == (includeLinks ? expectedNames : [:]))
            #expect(result.inlineFunctionSymbols == Set(functions.filter(\.isInline).map(\.symbol)))
            #expect(result.unemittedFunctionSymbols == (includeLinks
                ? Set(functions.filter(\.isInlineOnly).map(\.symbol)) : []))
            if lazy { #expect(!loaded.isEmpty) }
            else { #expect(loaded.isEmpty) }
        }
    }

    @Test(arguments: ["object", "llvmIR", "library"], [0, 2])
    func recordsEmissionStagesWithoutChangingIR(modeName: String, optimizationValue: Int) throws {
        let mode = try #require(EmitMode(rawValue: modeName))
        let optimization = try #require(OptimizationLevel(rawValue: optimizationValue))
        try withTemporaryFile(contents: "fun answer(): Int = 42") { sourcePath in
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let outputPath = directory.appendingPathComponent("output").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "TimingProbe", inputs: [sourcePath], outputPath: outputPath,
                    emit: mode, target: TargetTriple.hostDefault(), optLevel: optimization, includeStdlib: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            timer.beginPhase("Codegen")
            try CodegenPhase().run(ctx)
            timer.endPhase()
            let phase = try #require(timer.phaseRecords.first)
            func namesIn(_ records: [PhaseTimer.PhaseRecord]) -> [String] {
                records.flatMap { [$0.name] + namesIn($0.subRecords) }
            }
            let names = namesIn(phase.subRecords)
            for name in ["init", "linkInfo", "reflectionRecords", "initEmitter", "emit", "IR/reflection globals"] {
                #expect(names.contains(name))
            }
            if mode != .llvmIR {
                #expect(names.contains("initTarget"))
                #expect(names.contains("opt"))
                #expect(names.contains("write"))
                let objectPath = try #require(ctx.generatedObjectPath)
                #expect(FileManager.default.fileExists(atPath: objectPath))
            } else if optimization != .O0 {
                #expect(names.contains("opt"))
            }
            if mode == .library {
                #expect(names.contains("inlineKIRArtifacts"))
            }
            for sub in phase.subRecords {
                #expect(sub.startTime >= phase.startTime)
                #expect(sub.endTime <= phase.endTime)
            }
            if mode == .llvmIR {
                let timedIR = try String(contentsOfFile: outputPath + ".ll", encoding: .utf8)
                let untimed = CompilationContext(
                    options: ctx.options, sourceManager: ctx.sourceManager,
                    diagnostics: ctx.diagnostics, interner: ctx.interner
                )
                untimed.storeAST(try #require(ctx.ast))
                untimed.storeSema(try #require(ctx.sema))
                untimed.storeKIR(try #require(ctx.kir))
                try CodegenPhase().run(untimed)
                let untimedIR = try String(contentsOfFile: outputPath + ".ll", encoding: .utf8)
                #expect(timedIR == untimedIR)
            }
        }
    }

    @Test
    func runtimeProjectionPreservesImportedLibraryRecords() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func context(source: String, name: String, emit: EmitMode, searchPaths: [String] = []) throws -> CompilationContext {
            let sourcePath = directory.appendingPathComponent(name + ".kt").path
            try source.write(toFile: sourcePath, atomically: true, encoding: .utf8)
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: name, inputs: [sourcePath], outputPath: directory.appendingPathComponent(name).path,
                    emit: emit, searchPaths: searchPaths, target: TargetTriple.hostDefault(), includeStdlib: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
            return ctx
        }
        let library = try context(source: "package library\nclass Box<T>(val value: T)", name: "Library", emit: .library)
        let producerSema = try #require(library.sema)
        let producerKIR = try #require(library.kir)
        let producerInline = Set(producerKIR.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .function(function) = declaration, function.isInline else { return nil }
            return function.symbol
        })
        let producerRecords = MetadataEncoder().buildRecords(
            symbols: producerSema.symbols, types: producerSema.types, moduleName: "Library",
            interner: library.interner, functionLinkNames: [:],
            inlineFunctionSymbols: producerInline, runtimeReflectionOnly: true
        )
        try CodegenPhase().run(library)
        let libraryDir = directory.appendingPathComponent("Library.kklib")
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: libraryDir.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        #expect(manifest["precomputedReflectionRecords"] as? Bool == true)
        #expect(manifest["runtimeReflectionMetadataScope"] as? String == "public")
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        if bindings.arrayTypeFn != nil, bindings.constStringInContextFn != nil {
            let paths = try #require(manifest["objects"] as? [String])
            let producerBytes = RuntimeReflectionMetadataEmitter.serialize(producerRecords)
            #expect(!producerBytes.isEmpty)
            let embedded = try paths.contains { relative in
                try Data(contentsOf: libraryDir.appendingPathComponent(relative)).range(of: producerBytes) != nil
            }
            #expect(embedded)
        }
        let consumer = try context(
            source: "import library.Box\nfun keep(value: Box<Int>): Box<Int> = value",
            name: "Consumer", emit: .llvmIR, searchPaths: [directory.appendingPathComponent("Library.kklib").path]
        )
        let sema = try #require(consumer.sema)
        #expect(sema.symbols.allSymbols().contains { $0.flags.contains(.importedLibrary) })
        let encoder = MetadataEncoder()
        let projected = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Consumer",
            interner: consumer.interner, functionLinkNames: [:], runtimeReflectionOnly: true
        )
        for symbol in sema.symbols.allSymbols()
            where symbol.flags.contains(.importedLibrary) && sema.symbols.hasPendingImportedMetadata(for: symbol.id)
        {
            let fqName = symbol.fqName.map { consumer.interner.resolve($0) }.joined(separator: ".")
            #expect(!projected.contains { $0.fqName == fqName })
        }
        // Materialize bodies before comparing the two projection routes:
        // materialization may register member symbols. The producer already
        // embeds its own runtime reflection, so covered imports must not be
        // emitted by the consumer a second time.
        for symbol in sema.symbols.allSymbols() where symbol.flags.contains(.importedLibrary) {
            sema.symbols.ensureLazyImportedMetadataLoaded(for: symbol.id)
        }
        let full = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Consumer",
            interner: consumer.interner, functionLinkNames: [:]
        )
        #expect(full.contains { $0.fqName == "library.Box" && $0.nominalTypeParametersSignature != nil })
        let loadedProjected = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Consumer",
            interner: consumer.interner, functionLinkNames: [:], runtimeReflectionOnly: true
        )
        // This fixture has a single nominal and no overloaded declarations.
        // Match the precise imported record kind and qualified declaration name.
        struct RecordKey: Hashable {
            let kind: SymbolKind
            let fqName: String
        }
        func key(_ record: MetadataRecord) -> RecordKey {
            RecordKey(kind: record.kind, fqName: record.fqName)
        }
        let covered = Set(sema.symbols.allSymbols().compactMap { symbol -> RecordKey? in
            guard symbol.flags.contains(.importedLibrary),
                  symbol.flags.contains(.precomputedRuntimeReflection) else { return nil }
            return RecordKey(kind: symbol.kind, fqName: symbol.fqName.map(consumer.interner.resolve).joined(separator: "."))
        })
        let box = RecordKey(kind: .class, fqName: "library.Box")
        #expect(covered.contains(box))
        let precomputed = full.filter { covered.contains(key($0)) }
        #expect(!precomputed.isEmpty)
        #expect(Set(precomputed.map(key)).isSubset(of: Set(producerRecords.map(key))))
        #expect(!loadedProjected.contains { covered.contains(key($0)) })
        #expect(loadedProjected.contains { $0.fqName == "keep" })
        let expected = full.filter { !covered.contains(key($0)) }
        #expect(RuntimeReflectionMetadataEmitter.serialize(expected) == RuntimeReflectionMetadataEmitter.serialize(loadedProjected))
    }

    @Test
    func entryWrapperRecordsLLVMWorkWithoutChangingObject() throws {
        let session = LLVMBackendSession()
        let bindings = try #require(session.loadBindings())
        #expect(session.loadBindings() === bindings)
        let independentSession = LLVMBackendSession()
        let independentBindings = try #require(independentSession.loadBindings())
        #expect(independentBindings !== bindings)
        let firstContext = try #require(bindings.createContext())
        defer { bindings.disposeContext(firstContext) }
        let secondContext = try #require(bindings.createContext())
        defer { bindings.disposeContext(secondContext) }
        #expect(firstContext != secondContext)
        let timer = PhaseTimer()
        timer.beginPhase("Link")
        let timedPath = try LLVMEntryPointObjectEmitter(target: TargetTriple.hostDefault(), phaseTimer: timer, session: session)
            .emit(entrySymbol: "probe_entry")
        timer.endPhase()
        defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: timedPath).deletingLastPathComponent().path) }
        let untimedPath = try LLVMEntryPointObjectEmitter(target: TargetTriple.hostDefault())
            .emit(entrySymbol: "probe_entry")
        defer { try? FileManager.default.removeItem(atPath: URL(fileURLWithPath: untimedPath).deletingLastPathComponent().path) }
        let names = try #require(timer.phaseRecords.first).subRecords.map(\.name)
        #expect(names.contains("entry/backend init"))
        #expect(names.contains("entry/target machine"))
        #expect(names.contains("entry/object write"))
        #expect(names.contains("entry emission"))
        let timedObject = try Data(contentsOf: URL(fileURLWithPath: timedPath))
        #expect(!timedObject.isEmpty)
        #expect(timedObject == (try Data(contentsOf: URL(fileURLWithPath: untimedPath))))
    }
}
#endif
