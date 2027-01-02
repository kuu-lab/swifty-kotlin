#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ParallelCodegenEmissionTests {
    @Test(arguments: [
        "", "../escape", "a/b", "a\\b", ".hidden", "a..b", "a\u{0000}b", "a\nb", "a\u{007F}b",
        "a/\u{0301}b", "a\\\u{0301}b", ".\u{0301}hidden", "a..\u{0301}b",
    ])
    func invalidLibraryModuleNameFailsBeforeCodegenAndPathConstruction(name: String) {
        let options = CompilerOptions(
            moduleName: name, inputs: [], outputPath: "unused",
            emit: .library, target: TargetTriple.hostDefault(), includeStdlib: false
        )
        let ctx = makeBackendTestContext(options: options)
        #expect(throws: CompilerPipelineError.self) { try CodegenPhase().run(ctx) }
        #expect(ctx.diagnostics.diagnostics.contains { $0.message == CompilerOptions.invalidModuleNameMessage })
        let driver = CompilerDriver(backendPhases: { [] })
        let result = driver.runForTesting(options: options)
        #expect(result.exitCode == 1)
        #expect(result.diagnostics.contains { $0.message == CompilerOptions.invalidModuleNameMessage })
        #expect(throws: LLVMBackendError.self) {
            try NativeArtifactOutputPath.checked(moduleName: name, relativePath: "safe.o", under: ".")
        }
    }

    @Test
    func generatedArtifactPathsRemainInsideOutputDirectory() throws {
        let fm = FileManager.default
        #if os(macOS)
        // Existing /private/tmp directories and missing generated files receive
        // different Foundation symlink-resolution spellings on macOS.
        let fixture = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString)
        #else
        let fixture = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #endif
        let root = fixture.appendingPathComponent("output")
        let outside = fixture.appendingPathComponent("outside")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fixture) }
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("bitcode"), withIntermediateDirectories: true)
        for name in ["Main", "module_1", "my-module", "a.b", "日本語"] {
            for relativePath in ["\(name)_0.o", "\(name)_1.o", "bitcode/\(name)_0.bc"] {
                #expect(try NativeArtifactOutputPath.checked(
                    moduleName: name, relativePath: relativePath, under: root.path
                ) == root.path + "/" + relativePath)
            }
        }
        #expect(throws: LLVMBackendError.self) {
            try NativeArtifactOutputPath.checked(moduleName: "Main", relativePath: "../outside/Main_0.o", under: root.path)
        }
        let target = outside.appendingPathComponent("target.o")
        try Data().write(to: target)
        try fm.createSymbolicLink(at: root.appendingPathComponent("Main_0.o"), withDestinationURL: target)
        #expect(throws: LLVMBackendError.self) {
            try NativeArtifactOutputPath.checked(moduleName: "Main", relativePath: "Main_0.o", under: root.path)
        }
        // Resolving only the nonexistent leaf would miss either escape.
        try fm.createSymbolicLink(at: root.appendingPathComponent("escape"), withDestinationURL: outside)
        try fm.createSymbolicLink(
            at: root.appendingPathComponent("dangling.o"),
            withDestinationURL: outside.appendingPathComponent("not-created.o")
        )
        for path in ["escape/not-created.o", "dangling.o", "missing/not-created.o"] {
            #expect(throws: LLVMBackendError.self) {
                try NativeArtifactOutputPath.checked(moduleName: "Main", relativePath: path, under: root.path)
            }
        }
        let existing = root.appendingPathComponent("existing.o")
        try Data().write(to: existing)
        #expect(try NativeArtifactOutputPath.checked(
            moduleName: "Main", relativePath: "existing.o", under: root.path
        ) == existing.path)
        #if os(macOS)
        let aliasPath = String(root.path.dropFirst("/private".count))
        #expect(try NativeArtifactOutputPath.checked(
            moduleName: "Main", relativePath: "bitcode/new.bc", under: aliasPath
        ) == aliasPath + "/bitcode/new.bc")
        #endif
    }

    private static let source = """
        object Singleton { val v = 3 }
        open class Base(val x: Int) { open fun describe(): Int = x }
        class Derived(x: Int) : Base(x) { override fun describe(): Int = x * 2 }
        fun add(a: Int, b: Int): Int = a + b
        fun makeLambda(): (Int) -> Int = { it * 2 }
        fun fib(n: Int): Int = if (n <= 1) n else fib(n - 1) + fib(n - 2)
        fun manyArgs(a: Int, b: Int, c: Int, d: Int, e: Int): Int = a + b + c + d + e
        val topProp = 99
        var topVar = 1
        tailrec fun loop(n: Int, acc: Int): Int = if (n == 0) acc else loop(n - 1, acc + n)
        fun whenBranch(x: Int): Int = when (x) { 0 -> 10; 1 -> 20; else -> 30 }
        fun main() {
            val b = Derived(5)
            val l = makeLambda()
            topVar = add(fib(6), l(manyArgs(1, 2, 3, 4, 5))) + loop(10, 0) + whenBranch(2) + Singleton.v
        }
        """

    private func emitLLVMIR(
        inputPath: String,
        outputPath: String,
        frontendFlags: [String],
        timer: PhaseTimer? = nil
    ) throws -> String {
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "ParProbe", inputs: [inputPath], outputPath: outputPath,
                emit: .llvmIR, target: TargetTriple.hostDefault(),
                frontendFlags: frontendFlags, includeStdlib: false
            ),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)
        if let timer {
            ctx.installPhaseTimer(timer)
            timer.beginPhase("Codegen")
            try CodegenPhase().run(ctx)
            timer.endPhase()
        } else {
            try CodegenPhase().run(ctx)
        }
        let path = outputPath + ".ll"
        return try String(contentsOfFile: path, encoding: .utf8)
    }

    private func defineRows(_ ir: String) -> [String] {
        ir.components(separatedBy: "\n").filter { $0.hasPrefix("define ") }.sorted()
    }

    /// Private globals can be renamed when partition modules merge
    /// (`str_lit_150` → `str_lit_150.20`), so compare their contents — the
    /// initializer rows without the symbol name — rather than the names.
    private func globalContentRows(_ ir: String) -> [String] {
        ir.components(separatedBy: "\n").compactMap { line in
            guard line.hasPrefix("@"),
                  let range = line.range(of: " = ")
            else { return nil }
            return String(line[range.upperBound...])
        }.sorted()
    }

    /// External functions actually invoked by the emitted code. Dead
    /// `declare` rows are not compared: LLVMLinkModules2 drops unreferenced
    /// declarations (e.g. the unconditional coroutine-root declares) that the
    /// serial module retains.
    private func calledSymbols(_ ir: String) -> [String] {
        ir.components(separatedBy: "\n").compactMap { line -> String? in
            guard let call = line.range(of: " call ") ?? line.range(of: " invoke "),
                  let at = line.range(of: "@", range: call.upperBound..<line.endIndex)
            else { return nil }
            let tail = line[at.upperBound...]
            let name = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
            return name.isEmpty ? nil : String(name)
        }.sorted()
    }

    @Test
    func partitionFunctionCatalogPreservesNamesAndDeclarationOrder() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        let file = FileID(rawValue: 1)
        let range = SourceRange(
            start: SourceLocation(file: file, offset: 0),
            end: SourceLocation(file: file, offset: 1)
        )
        let name = interner.intern("overloaded")
        let package = interner.intern("sample")
        func function(arity: Int, inline: Bool = false, inlineOnly: Bool = false) -> KIRFunction {
            let symbol = symbols.define(kind: .function, name: name, fqName: [package, name],
                                        declSite: nil, visibility: .public)
            return KIRFunction(
                symbol: symbol, name: name,
                params: (0..<arity).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: types.stringType) },
                returnType: types.stringType, body: [], isSuspend: false, isInline: inline,
                isInlineOnly: inlineOnly, sourceRange: range
            )
        }
        let first = function(arity: 1)
        let second = function(arity: 1, inline: true)
        let third = function(arity: 0)
        let skipped = function(arity: 1, inline: true, inlineOnly: true)
        symbols.setAnnotations(
            [MetadataAnnotationRecord(annotationFQName: "kotlin.jvm.JvmName", arguments: ["\"renamedForJava\""])],
            for: second.symbol
        )
        let facade = [file.rawValue: "SpecialFacade"]
        let ordered = [second, first, third]
        func makeEmitter() -> NativeEmitter {
            NativeEmitter(
                target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
                module: KIRModule(files: [], arena: arena), interner: interner,
                moduleName: "Catalog", typeSystem: types, symbols: symbols,
                fileFacadeNamesByFileID: facade, linkOnceODRSymbols: [first.symbol, second.symbol]
            )
        }
        #expect(makeEmitter().emittableFunctionNames().isEmpty)
        _ = arena.appendDecl(.function(second))
        #expect(makeEmitter().emittableFunctionNames().map { $0.0.symbol } == [second.symbol])
        _ = arena.appendDecl(.global(KIRGlobal(symbol: SymbolID(rawValue: 900), type: types.intType)))
        _ = arena.appendDecl(.function(skipped))
        _ = arena.appendDecl(.function(first))
        _ = arena.appendDecl(.function(third))

        let emitter = makeEmitter()
        let rows = emitter.emittableFunctionNames()
        let expectedNames = ordered.map {
            CodegenSymbolSupport.cFunctionSymbol(
                for: $0, interner: interner, moduleName: "Catalog", symbols: symbols,
                fileFacadeNamesByFileID: facade
            )
        }
        #expect(rows.map { $0.0.symbol } == ordered.map(\.symbol))
        #expect(rows.map { $0.1 } == expectedNames)
        #expect(Set(expectedNames).count == ordered.count)
        #expect(expectedNames[0].contains("renamedForJava"))
        #expect(expectedNames[0] != CodegenSymbolSupport.cFunctionSymbol(
            for: second, interner: interner, moduleName: "Catalog", symbols: symbols
        ))

        let context = try #require(bindings.createContext())
        defer { bindings.disposeContext(context) }
        let llvmModule = try #require(bindings.createModule(name: "Catalog", context: context))
        defer { bindings.disposeModule(llvmModule) }
        let int64 = try #require(bindings.int64Type(context: context))
        let thrownPointer = try #require(bindings.pointerType(int64, addressSpace: 0))
        let lowering = try #require(emitter.makeLLVMTypeLowering(context: context, int64Type: int64))
        let declared = try emitter.declareFunctions(
            llvmModule: llvmModule, int64Type: int64, outThrownPointerType: thrownPointer,
            typeLowering: lowering, runtimeCallbackRawABISymbols: [second.symbol],
            definedSymbols: [first.symbol]
        )
        #expect(declared.emittableFunctions.map { $0.1 } == expectedNames.sorted())
        #expect(declared.internalFunctions.count == ordered.count)
        #expect(declared.internalFunctions[skipped.symbol] == nil)
        for (function, linkName) in rows {
            let emitted = try #require(declared.internalFunctions[function.symbol])
            #expect(bindings.getNamedFunction(module: llvmModule, name: linkName) == emitted.value)
        }
        let lookup = NativeEmitter.FunctionLookupKey(name: "overloaded", parameterCount: 1)
        #expect(declared.internalFunctionsByLookupKey[lookup]?.map(\.symbol) == [second.symbol, first.symbol])
        let raw = try #require(declared.internalFunctions[second.symbol])
        #expect(raw.type == bindings.functionType(
            returnType: int64, parameters: [int64, thrownPointer], isVarArg: false
        ))
        let normal = try #require(declared.internalFunctions[first.symbol])
        #expect(normal.type == bindings.functionType(
            returnType: lowering.stringStructType,
            parameters: [lowering.stringStructType, thrownPointer], isVarArg: false
        ))
        let ir = try #require(bindings.printModule(llvmModule))
        let declarationRows = ir.components(separatedBy: "\n").filter { $0.hasPrefix("declare ") }
        #expect(declarationRows.contains { $0.contains("@\(expectedNames[1])(") && $0.contains("linkonce_odr") })
        #expect(declarationRows.contains { $0.contains("@\(expectedNames[0])(") && !$0.contains("linkonce_odr") })
    }

    @Test
    func partitionedEmissionRunsAndCoversSerialDefinitions() throws {
        try withTemporaryFile(contents: Self.source) { path in
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }

            let timer = PhaseTimer()
            let parallelIR = try emitLLVMIR(
                inputPath: path,
                outputPath: directory.appendingPathComponent("par").path,
                frontendFlags: ["codegen-parallel", "jobs=4"],
                timer: timer
            )
            let phase = try #require(timer.phaseRecords.first)
            func namesIn(_ records: [PhaseTimer.PhaseRecord]) -> [String] {
                records.flatMap { [$0.name] + namesIn($0.subRecords) }
            }
            #expect(namesIn(phase.subRecords).filter { $0 == "IR/merged function catalog" }.count == 1)
            #expect(namesIn(phase.subRecords).contains("IR/partition merge"))
            #expect(namesIn(phase.subRecords).filter { $0 == "IR/merged global catalog" }.count == 1)

            let serialTimer = PhaseTimer()
            let serialIR = try emitLLVMIR(
                inputPath: path,
                outputPath: directory.appendingPathComponent("ser").path,
                frontendFlags: [],
                timer: serialTimer
            )
            let serialPhase = try #require(serialTimer.phaseRecords.first)
            #expect(!namesIn(serialPhase.subRecords).contains("IR/merged global catalog"))
            #expect(!defineRows(serialIR).isEmpty)
            #expect(defineRows(parallelIR) == defineRows(serialIR))
            #expect(globalContentRows(parallelIR) == globalContentRows(serialIR))
            #expect(calledSymbols(parallelIR) == calledSymbols(serialIR))
        }
    }

    @Test
    func partitionedEmissionIsDeterministic() throws {
        try withTemporaryFile(contents: Self.source) { path in
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }

            let first = try emitLLVMIR(
                inputPath: path,
                outputPath: directory.appendingPathComponent("a").path,
                frontendFlags: ["codegen-parallel", "jobs=4"]
            )
            let second = try emitLLVMIR(
                inputPath: path,
                outputPath: directory.appendingPathComponent("b").path,
                frontendFlags: ["codegen-parallel", "jobs=4"]
            )
            #expect(first == second)
        }
    }

    @Test
    func partitionedEmissionInitializesGCRootsInSlotOrder() throws {
        let source = """
            class Box(val value: Int)
            fun combine(a: Box, b: Box): Int = Box(a.value + b.value).value
            fun main() { combine(Box(1), Box(2)) }
            """
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputPath + ".ll") }
            let ir = try emitLLVMIR(
                inputPath: path, outputPath: outputPath, frontendFlags: ["codegen-parallel", "jobs=2"]
            )
            let function = try #require(ir.components(separatedBy: "\ndefine ").first { definition in
                definition.prefix(while: { $0 != "\n" }).contains("combine")
            })
            let registration = try #require(function.range(of: "@__kk_gc_frame_enter_traced"))
            let instructions = function[..<registration.lowerBound].split(separator: "\n")
            let declared = instructions.compactMap { line -> Substring? in
                let fields = line.split(separator: " ")
                guard fields.count > 2, fields[0].hasPrefix("%gc_"), fields[2] == "getelementptr" else { return nil }
                return fields[0]
            }
            let initialized = instructions.compactMap { line -> Substring? in
                let fields = line.split(separator: " ")
                guard fields.starts(with: ["store", "i64", "0,", "ptr"]), fields.count > 4,
                      fields[4].hasPrefix("%gc_")
                else { return nil }
                return fields[4].dropLast()
            }
            #expect(declared.count >= 2)
            #expect(initialized == declared)
        }
    }

    @Test
    func partitionedEmissionLinksAndRuns() throws {
        try withTemporaryFile(contents: Self.source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputPath) }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "ParRun", inputs: [path], outputPath: outputPath,
                    emit: .executable, target: TargetTriple.hostDefault(),
                    frontendFlags: ["codegen-parallel", "jobs=4"], includeStdlib: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            timer.beginPhase("Codegen")
            try CodegenPhase().run(ctx)
            timer.endPhase()
            try LinkPhase().run(ctx)
            func namesIn(_ records: [PhaseTimer.PhaseRecord]) -> [String] {
                records.flatMap { [$0.name] + namesIn($0.subRecords) }
            }
            let phase = try #require(timer.phaseRecords.first)
            #expect(namesIn(phase.subRecords).contains("IR/partition function catalog"))
            #expect(namesIn(phase.subRecords).contains("IR+obj/partition parallel"))
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0)
        }
    }

    @Test
    func libraryPartitionedEmissionProducesMultipleObjectsAndLinks() throws {
        try withTemporaryFile(contents: Self.source) { libSourcePath in
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }

            let libBase = directory.appendingPathComponent("ParLib").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "ParLib",
                    inputs: [libSourcePath],
                    outputPath: libBase,
                    emit: .library,
                    target: TargetTriple.hostDefault(),
                    frontendFlags: ["codegen-parallel", "jobs=4"],
                    includeStdlib: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            timer.beginPhase("Codegen")
            try CodegenPhase().run(ctx)
            timer.endPhase()

            func namesIn(_ records: [PhaseTimer.PhaseRecord]) -> [String] {
                records.flatMap { [$0.name] + namesIn($0.subRecords) }
            }
            let phase = try #require(timer.phaseRecords.first)
            #expect(namesIn(phase.subRecords).contains("IR/partition function catalog"))
            #expect(namesIn(phase.subRecords).contains("IR+obj/partition parallel"))

            let kklibDir = libBase + ".kklib"
            let manifestURL = URL(fileURLWithPath: kklibDir).appendingPathComponent("manifest.json")
            let manifestData = try Data(contentsOf: manifestURL)
            let manifest = try #require(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
            let objects = try #require(manifest["objects"] as? [String])
            #expect(objects.count == 5)
            for relPath in objects {
                let objPath = URL(fileURLWithPath: kklibDir).appendingPathComponent(relPath).path
                #expect(FileManager.default.fileExists(atPath: objPath))
            }

            let mainPath = directory.appendingPathComponent("main.kt").path
            let exePath = directory.appendingPathComponent("main_out").path
            try """
            fun main() {
                topVar = add(fib(5), Derived(3).describe()) + Singleton.v
            }
            """.write(toFile: mainPath, atomically: true, encoding: .utf8)

            let mainCtx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "UseParLib",
                    inputs: [mainPath],
                    outputPath: exePath,
                    emit: .executable,
                    searchPaths: [kklibDir],
                    target: TargetTriple.hostDefault(),
                    includeStdlib: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(mainCtx)
            try LoweringPhase().run(mainCtx)
            try CodegenPhase().run(mainCtx)
            try LinkPhase().run(mainCtx)

            let result = try CommandRunner.run(executable: exePath, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
        }
    }
}
#endif
