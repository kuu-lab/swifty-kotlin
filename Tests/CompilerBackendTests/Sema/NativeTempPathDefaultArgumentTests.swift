@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeTempPathDefaultArgumentTests {
    private func addDeclarations(to context: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["__bundled_native/TempFile.kt", "__bundled_native/TempDirectory.kt"] {
            let file = try #require(sources.first { $0.path == path })
            _ = context.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
    }

    private let namedCalls = """
    import java.io.File
    import kotlin.io.createTempFile
    import kotlin.io.createTempDir
    fun fileSuffix(): File = createTempFile(suffix = ".txt")
    fun fileDirectory(root: File): File = createTempFile(directory = root)
    fun fileBoth(root: File): File = createTempFile(directory = root, suffix = ".txt")
    fun dirSuffix(): File = createTempDir(suffix = ".txt")
    fun dirDirectory(root: File): File = createTempDir(directory = root)
    fun dirBoth(root: File): File = createTempDir(directory = root, suffix = ".txt")
    """

    private let legacyCalls = """
    fun file0(): File = createTempFile()
    fun file1(): File = createTempFile("sample")
    fun file2(): File = createTempFile("sample", null)
    fun file3(root: File): File = createTempFile(directory = root, suffix = null, prefix = "sample")
    fun dir0(): File = createTempDir()
    fun dir1(): File = createTempDir("sample")
    fun dir2(): File = createTempDir("sample", null)
    fun dir3(root: File): File = createTempDir(directory = root, suffix = null, prefix = "sample")
    """

    @Test(arguments: [false, true])
    func namedOmissionsUseOrdinaryDefaultsThroughSourceAndFreshLibrary(artifact: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("TempPathDefaults.kklib")
        if artifact {
            let producer = makeCompilationContext(inputs: [], moduleName: "TempPathDefaults",
                emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addDeclarations(to: producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }

        let path = "/virtual/temp-path-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "TempPathCaller", emit: .object,
            includeStdlib: false, stdlibLibraryPath: artifact ? library.path : nil)
        if !artifact { try addDeclarations(to: ctx) }
        let calls = "@file:Suppress(\"DEPRECATION_ERROR\")\n" + namedCalls + "\n" + legacyCalls
        _ = ctx.sourceManager.addFile(path: path, contents: Data(calls.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        var wrappers: [String: SymbolID] = [:]
        for (api, tag) in [("createTempFile", "file"), ("createTempDir", "dir")] {
            let fqName = ["kotlin", "io", api].map(ctx.interner.intern)
            let overloads = sema.symbols.lookupAll(fqName: fqName)
            #expect(overloads.count == 4)
            let wrapper = try #require(overloads.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 3
            })
            wrappers[api] = wrapper
            let signature = try #require(sema.symbols.functionSignature(for: wrapper))
            #expect(signature.valueParameterHasDefaultValues == [true, true, true])
            #expect(sema.symbols.externalLinkName(for: wrapper) == nil)
            #expect(ctx.symbol("kotlin.io." + api + "Runtime") == nil)

            for (suffix, mask) in [("Suffix", 5), ("Directory", 3), ("Both", 1)] {
                let body = try findKIRFunctionBody(named: tag + suffix, in: module, interner: ctx.interner)
                let maskValue = try #require(body.compactMap { instruction -> KIRExprID? in
                    guard case let .call(callee, _, arguments, _, _, _, _, _) = instruction,
                          callee == SyntheticSymbolScheme.defaultStubSymbol(for: wrapper),
                          arguments.count == 4 else { return nil }
                    return arguments.last
                }.first)
                #expect(body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                    return result == maskValue && value == Int64(mask)
                })
            }
            for (arity, linkSuffix) in [(0, "_default"), (1, "_prefix"), (2, "_prefix_suffix")] {
                let body = try findKIRFunctionBody(named: tag + String(arity), in: module, interner: ctx.interner)
                #expect(body.contains { instruction in
                    guard case let .call(_, name, args, _, canThrow, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(name) == "__kk_io_" + api + linkSuffix
                        && args.count == arity && canThrow
                })
            }
            let explicit = try findKIRFunctionBody(named: tag + "3", in: module, interner: ctx.interner)
            #expect(explicit.contains { instruction in
                guard case let .call(callee, _, args, _, canThrow, _, _, _) = instruction else { return false }
                return callee == wrapper && args.count == 3 && canThrow
            })
        }
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        if !artifact {
            let lowered = try #require(ctx.kir)
            let functions = findAllKIRFunctions(in: lowered)
            for (api, wrapper) in wrappers {
                let stub = try #require(functions.first {
                    $0.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: wrapper)
                })
                #expect(stub.body.contains { instruction in
                    guard case let .constValue(_, .stringLiteral(value)) = instruction else { return false }
                    return ctx.interner.resolve(value) == "tmp"
                })
                #expect(stub.body.contains { instruction in
                    if case .constValue(_, .null) = instruction { return true }
                    return false
                })
                let implementation = try #require(functions.first { $0.symbol == wrapper })
                #expect(implementation.body.contains { instruction in
                    guard case let .call(_, name, args, _, canThrow, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(name) == "__kk_io_" + api && args.count == 3 && canThrow
                })
                #expect(!functions.contains { ctx.interner.resolve($0.name) == api + "Runtime" })
            }
        }
    }

    @Test
    func namedOmissionsRemainErrorDeprecatedAndInvalidNamesAreRejected() throws {
        func diagnostics(_ source: String) throws -> [Diagnostic] {
            let path = "/virtual/temp-path-negative.kt"
            let ctx = makeCompilationContext(inputs: [path], moduleName: "TempPathNegative", includeStdlib: false)
            try addDeclarations(to: ctx)
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try runSema(ctx)
            return ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        }
        let deprecated = try diagnostics(namedCalls)
        #expect(deprecated.count == 6)
        #expect(deprecated.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
        let invalid = try diagnostics("""
        @file:Suppress("DEPRECATION_ERROR")
        import kotlin.io.createTempFile
        import kotlin.io.createTempDir
        fun a() = createTempFile(prefix = null)
        fun b() = createTempDir(prefix = null)
        fun c() = createTempFile(unknown = "x")
        fun d() = createTempDir(unknown = "x")
        """)
        #expect(invalid.count == 4)
        #expect(invalid.allSatisfy { $0.code != "KSWIFTK-SEMA-DEPRECATED" })
    }
}
