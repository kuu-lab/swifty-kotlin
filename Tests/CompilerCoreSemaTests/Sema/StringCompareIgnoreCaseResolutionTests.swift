import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringCompareIgnoreCaseResolutionTests {
    @Test(arguments: ["lexical", "bundled", "both"])
    func twoArgumentCompareUsesSelectedDeclaration(mode: String) throws {
        let lexical = mode != "bundled"
        let bundledSource = mode != "lexical"
        let manager = SourceManager()
        let path = "compare-user.kt"
        _ = manager.addFile(path: path, contents: Data("""
        package custom
        \(lexical ? "fun String.compareTo(other: String, ignoreCase: Boolean): Int = if (ignoreCase) 667 else -667" : "")
        fun explicit(value: String): Int = value.compareTo("a", ignoreCase = true)
        fun nullable(value: String?): Int? = value?.compareTo("a", ignoreCase = false)
        """.utf8))
        if bundledSource {
            _ = manager.addFile(path: "__bundled_kotlin/text/StringComparison.kt", contents: Data("""
            package kotlin.text
            fun String.compareTo(other: String, ignoreCase: Boolean): Int = 333
            """.utf8), origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringCompareOverload", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for caller in ["explicit", "nullable"] {
            let f = try #require(kir.arena.declarations.compactMap { d -> KIRFunction? in
                guard case let .function(f) = d, f.name == context.interner.intern(caller) else { return nil }
                return f
            }.first)
            let call = f.body.compactMap { insn -> SymbolID? in
                guard case let .call(id?, _, arguments, _, _, _, _, _) = insn,
                      arguments.count == 3,
                      sema.symbols.symbol(id)?.name == context.interner.intern("compareTo") else { return nil }
                return id
            }
            let id = try #require(call.count == 1 ? call.first : nil)
            let expected = lexical ? ["custom", "compareTo"] : ["kotlin", "text", "compareTo"]
            #expect(sema.symbols.symbol(id)?.fqName == expected.map(context.interner.intern))
        }
    }

    @Test
    func bootstrapReportsMissingTwoArgumentExtensionWithoutAffectingBinaryCompare() throws {
        let manager = SourceManager()
        let path = "bootstrap-string-compare.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun binary(value: String): Int = value.compareTo("a")
        fun needsExtension(value: String): Int = value.compareTo("a", true)
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapStringCompare", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let unresolved = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }
        #expect(unresolved.count == 1)
        #expect(unresolved.first?.message.contains("'compareTo'") == true)
    }

    @Test
    func bootstrapCompareRequiresNonNullableOperand() throws {
        let manager = SourceManager()
        let path = "bootstrap-string-operand.kt"
        _ = manager.addFile(path: path, contents: Data("""
        fun binary(left: String, right: String): Int = left.compareTo(right)
        fun safe(left: String?, right: String): Int? = left?.compareTo(right)
        fun narrowed(left: String, right: String?): Int =
            if (right != null) left.compareTo(right) else 0
        fun bad(left: String, right: String?): Int = left.compareTo(right)
        fun badSafe(left: String?, right: String?): Int? = left?.compareTo(right)
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "BootstrapStringOperand", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024"])
    }
}
