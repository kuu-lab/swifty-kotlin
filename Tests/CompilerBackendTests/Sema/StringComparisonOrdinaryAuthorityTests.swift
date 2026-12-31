@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringComparisonOrdinaryAuthorityTests {
    private let annotationsPath = "__bundled_kotlin/internal/Annotations.kt"
    private let basicsPath = "__bundled_kotlin/text/StringBasics.kt"

    // Keep only the actual bundled bridge and its public declaration. The
    // unrelated StringBuilder/exception functions need additional stdlib
    // dependencies that do not participate in this scoped ownership test.
    private func bundledFiles(canonical: Bool) throws -> [(String, Data)] {
        let root = try BundledStdlib.stdlibResourceRoot()
        let annotations = try Data(contentsOf: root.appendingPathComponent("kotlin/internal/Annotations.kt"))
        guard canonical else { return [(annotationsPath, annotations)] }
        let contents = try String(contentsOf: root.appendingPathComponent("kotlin/text/StringBasics.kt"), encoding: .utf8)
        let blocks = [
            "package kotlin.text",
            "import kotlin.internal.KsSymbolName",
            """
            @KsSymbolName("__kk_string_compareTo_member")
            private external fun String.__kkStringCompareTo(other: String): Int
            """,
            "public infix operator fun String.compareTo(other: String): Int = __kkStringCompareTo(other)",
        ]
        for block in blocks {
            try #require(contents.components(separatedBy: block).count == 2)
        }
        return [(annotationsPath, annotations), (basicsPath, Data((blocks.joined(separator: "\n\n") + "\n").utf8))]
    }

    private func context(
        _ source: String, target: TargetTriple, mode: String, library: String? = nil
    ) throws -> CompilationContext {
        let path = "string-comparison-consumer.kt"
        let ctx = CompilationContext(options: CompilerOptions(
            moduleName: "StringComparisonConsumer", inputs: [path], outputPath: "unused.kir",
            emit: .kirDump, target: target, includeStdlib: false,
            stdlibLibraryPath: library, allowDefaultStdlibLibrary: false
        ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if mode == "canonical" || mode == "partial" {
            for (file, data) in try bundledFiles(canonical: mode == "canonical") {
                _ = ctx.sourceManager.addFile(path: file, contents: data, origin: .bundledStdlib)
            }
        } else if mode == "two-argument" {
            // The original lexical two-argument contract fixture is
            // deliberately not a replacement for the genuine binary source.
            _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/text/ComparisonFixture.kt", contents: Data("""
                package kotlin.text
                fun String.compareTo(other: String, ignoreCase: Boolean): Int = 333
                """.utf8), origin: .bundledStdlib)
        } else if mode == "collision" {
            _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/text/DistinctComparisonFixture.kt", contents: Data("""
                package kotlin.text
                fun String.compareTo(marker: Int): Int = marker
                """.utf8), origin: .bundledStdlib)
        }
        return ctx
    }

    private var positiveSource: String {
        """
        package custom
        fun String.compareTo(other: Int): Int = other
        fun direct(value: String, other: String): Int = value.compareTo(other = other)
        fun safe(value: String?, other: String): Int? = value?.compareTo(other)
        fun lexical(value: String): Int = value.compareTo(5)
        """
    }

    private var negativeSource: String {
        """
        package custom
        fun String.compareTo(other: Int): Int = other
        fun wrong(value: String): Int = value.compareTo(wrong = "a")
        fun generic(value: String): Int = value.compareTo<String, String>("a")
        fun nullable(value: String, other: String?): Int = value.compareTo(other)
        fun safeWrong(value: String?): Int? = value?.compareTo(wrong = "a")
        """
    }

    private func body(_ name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        return try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  ctx.interner.resolve(function.name) == name,
                  case let .expr(expr, _) = function.body
            else { return nil }
            return expr
        }.first)
    }

    private func checkPositive(_ ctx: CompilationContext, mode: String) throws {
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let canonical = mode == "canonical" || mode == "fresh"
        let owner = canonical ? ["kotlin", "text", "compareTo"] : ["kotlin", "String", "compareTo"]
        var rows = [("direct", owner, false, 2), ("safe", owner, true, 2),
                    ("lexical", ["custom", "compareTo"], false, 2)]
        if mode == "two-argument" {
            rows += [("two", ["kotlin", "text", "compareTo"], false, 3),
                     ("twoSafe", ["kotlin", "text", "compareTo"], true, 3)]
        }
        for (name, expected, nullable, arity) in rows {
            let expr = try body(name, in: ctx)
            let binding = try #require(sema.bindings.callBinding(for: expr))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == expected)
            #expect(sema.bindings.callableTarget(for: expr) == .symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == (arity == 3 ? [0: 0, 1: 1] : [0: 0]))
            #expect(sema.bindings.exprType(for: expr) == (nullable ? sema.types.makeNullable(sema.types.intType) : sema.types.intType))
            #expect(signature.receiverType == sema.types.stringType)
            #expect(signature.parameterTypes == (arity == 3
                ? [sema.types.stringType, sema.types.booleanType]
                : [name == "lexical" ? sema.types.intType : sema.types.stringType]))
            #expect(signature.returnType == sema.types.intType)
            if name == "direct" || name == "safe" {
                if canonical {
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    if mode == "fresh" {
                        #expect(sema.symbols.isImportedStdlibSymbol(binding.chosenCallee))
                    } else {
                        #expect(symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == basicsPath)
                    }
                } else {
                    #expect(sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == "__kk_string_compareTo_member")
                }
            }
        }
        if canonical {
            let bootstrap = ["kotlin", "String", "compareTo"].map(ctx.interner.intern)
            #expect(!sema.symbols.lookupAll(fqName: bootstrap).contains {
                sema.symbols.isSyntheticStubSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.stringType]
            })
        }
        for lowered in [false, true] {
            if lowered { try LoweringPhase().run(ctx) }
            let kir = try #require(ctx.kir)
            for (name, expected, nullable, arity) in rows {
                let function = try #require(kir.arena.declarations.compactMap { decl -> KIRFunction? in
                    guard case let .function(f) = decl, ctx.interner.resolve(f.name) == name else { return nil }
                    return f
                }.first)
                let calls = function.body.enumerated().compactMap { index, insn -> Int? in
                    guard case let .call(id, callee, args, _, _, _, _, _) = insn,
                          args.count == arity
                    else { return nil }
                    if !canonical && name == "direct" {
                        return ctx.interner.resolve(callee) == "kk_string_compareTo_flat" ? index : nil
                    }
                    return id.flatMap { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) } == expected
                        ? index : nil
                }
                try #require(calls.count == 1)
                if nullable {
                    #expect(function.body[..<calls[0]].contains {
                        if case .jumpIfNotNull = $0 { return true }; return false
                    })
                }
            }
        }
        #expect(!ctx.diagnostics.hasError)
    }

    private func checkNegative(_ ctx: CompilationContext) throws {
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        for name in ["wrong", "generic", "nullable", "safeWrong"] {
            let expr = try body(name, in: ctx)
            #expect(sema.bindings.callBinding(for: expr) == nil)
            #expect(sema.bindings.callableTarget(for: expr) == nil)
            #expect(sema.bindings.exprType(for: expr) == sema.types.errorType)
        }
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code).sorted()
                == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473"])
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
    }

    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI, .wasmJS], ["bare", "partial", "canonical", "two-argument"])
    func binaryComparisonUsesOrdinarySourceOrBootstrap(target: TargetTriple, mode: String) throws {
        let extra = mode == "two-argument" ? """

        fun two(value: String, other: String): Int = value.compareTo(other, ignoreCase = true)
        fun twoSafe(value: String?, other: String): Int? = value?.compareTo(other, ignoreCase = false)
        """ : ""
        try checkNegative(context(negativeSource, target: target, mode: mode))
        try checkPositive(context(positiveSource + extra, target: target, mode: mode), mode: mode)
    }

    @Test
    func freshScopedArtifactOwnsBinaryComparison() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ScopedStringComparison.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "ScopedStringComparison", emit: .library,
            outputPath: library.path, includeStdlib: false, stdlibOnly: true,
            allowDefaultStdlibLibrary: false, target: .hostDefault())
        for (path, data) in try bundledFiles(canonical: true) {
            _ = producer.sourceManager.addFile(path: path, contents: data, origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
        #expect(records.contains { $0.fqName == "kotlin.text.compareTo" && $0.kind == .function && $0.arity == 1 })
        try checkNegative(context(negativeSource, target: .hostDefault(), mode: "fresh", library: library.path))
        try checkPositive(context(positiveSource, target: .hostDefault(), mode: "fresh", library: library.path), mode: "fresh")
    }

    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI, .wasmJS])
    func sameArityBundledCollisionDoesNotClaimBootstrap(target: TargetTriple) throws {
        // Broader collision with missing canonical binary comparison is
        // intentionally outside the scoped migration. Preserve the genuine
        // distinct declaration and don't register a conflicting stub.
        let ctx = try context("""
            package custom
            fun distinct(value: String): Int = value.compareTo(marker = 5)
            """, target: target, mode: "collision")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let expr = try body("distinct", in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: expr))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "compareTo"])
        #expect(sema.bindings.exprType(for: expr) == sema.types.intType)
        #expect(binding.parameterMapping == [0: 0])
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes == [sema.types.intType])
        #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
        #expect(!sema.symbols.lookupAll(fqName: ["kotlin", "String", "compareTo"].map(ctx.interner.intern)).contains {
            sema.symbols.isSyntheticStubSymbol($0)
        })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
    }
}
