@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CInteropSizeOfSourceOwnershipTests {
    private func addFixture(to ctx: CompilationContext, sourceOwned: Bool) throws {
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt"] + (sourceOwned ? ["/cinterop/CVariableSize.kt"] : []) {
            let file = try #require(bundled.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
        }
        _ = ctx.sourceManager.addFile(
            path: "/virtual/size-of-print.kt",
            contents: Data("""
            @kotlin.internal.KsSymbolName("__kk_println_raw")
            public external fun printRaw(value: String): Unit
            """.utf8), origin: .bundledStdlib
        )
    }

    private let program = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.ByteVar
        import kotlinx.cinterop.ShortVar
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.LongVar
        import kotlinx.cinterop.CVariable
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CEnumVar
        import kotlinx.cinterop.sizeOf
        fun narrow(): Long = sizeOf<ByteVar>()
        fun medium(): Long = sizeOf<ShortVar>()
        fun word(): Long = sizeOf<IntVar>()
        fun wide(): Long = sizeOf<LongVar>()
        fun aggregate(): Long = sizeOf<CStructVar>()
        fun enumeration(): Long = sizeOf<CEnumVar>()
        public inline fun <reified T : CVariable> forwarded(): Long = sizeOf<T>()
        fun main() {
            printRaw(if (narrow() == 1L && medium() == 2L && word() == 4L && wide() == 8L) "widths" else "bad")
            printRaw(if (aggregate() == 8L && enumeration() == 4L) "aggregate" else "bad")
            printRaw(if (forwarded<IntVar>() == 4L && forwarded<LongVar>() == 8L) "forwarded" else "bad")
        }
        """

    private func prepare(mode: String, directory: URL) throws -> CompilationContext {
        let library = directory.appendingPathComponent("Layout.kklib")
        let executable = directory.appendingPathComponent("layout")
        let sourceOwned = mode == "source" || mode == "artifact"
        let imported = mode == "artifact" || mode == "legacyArtifact"
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "Layout", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addFixture(to: producer, sourceOwned: sourceOwned)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/size-of-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .executable, outputPath: executable.path,
            includeStdlib: false, stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if !imported { try addFixture(to: ctx, sourceOwned: sourceOwned) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "sizeOf"].map(ctx.interner.intern)
        let linked = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.externalLinkName(for: $0) == "kk_cinterop_sizeof"
        }
        try #require(linked.count == 1)
        let declaration = try #require(linked.first)
        let symbol = try #require(sema.symbols.symbol(declaration))
        if mode == "source" {
            #expect(symbol.declSite != nil)
            #expect(!symbol.flags.contains(.synthetic))
        } else if mode == "artifact" {
            #expect(sema.symbols.isImportedStdlibSymbol(declaration))
        } else {
            #expect(symbol.flags.contains(.synthetic))
        }
        let signature = try #require(sema.symbols.functionSignature(for: declaration))
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.longType)
        #expect(signature.typeParameterSymbols.count == 1)
        #expect(signature.reifiedTypeParameterIndices == [0])
        let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
        let bound = sema.types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        #expect(signature.typeParameterUpperBoundsList == [[bound]])
        return ctx
    }

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func sizeOfUsesOrdinaryReifiedDeclaration(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let ctx = try prepare(mode: mode, directory: directory)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for name in ["narrow", "medium", "word", "wide", "aggregate", "enumeration", "forwarded"] {
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.filter { instruction in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == "kk_cinterop_sizeof" else { return false }
                #expect(args.count == 1)
                #expect(!canThrow)
                return true
            }
            #expect(calls.count == 1)
        }
    }

    #if os(macOS)
    @Test(arguments: ["source", "artifact", "legacyArtifact"])
    func sizeOfNativeLayoutUsesReifiedToken(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let ctx = try prepare(mode: mode, directory: directory)
        try CodegenPhase().run(ctx)
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: directory.appendingPathComponent("layout").path, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == "widths\naggregate\nforwarded\n")
    }
    #endif

    @Test(arguments: [false, true])
    func sizeOfRejectsNonCVariable(sourceOwned: Bool) throws {
        let path = "/virtual/size-of-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try addFixture(to: ctx, sourceOwned: sourceOwned)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.sizeOf
            fun bad(): Long = sizeOf<String>()
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
    }
}
