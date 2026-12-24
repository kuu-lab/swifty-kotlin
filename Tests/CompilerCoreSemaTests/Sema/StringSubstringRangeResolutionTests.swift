import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringSubstringRangeResolutionTests {
    @Test
    func structuralStringSelectsExactRangeAndLexicalOverloads() throws {
        let path = "substring-range.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        package lexical
        fun String.substring(tag: Boolean): Int = 42
        fun nominal(value: String, r: IntRange): String = value.substring(range = r)
        fun literal(value: String): String = value.substring(1..2)
        fun safe(value: String?, r: IntRange): String? = value?.substring(r)
        fun user(value: String): Int = value.substring(tag = true)
        fun charSequence(value: CharSequence, r: IntRange): String = value.substring(r)
        """.utf8))
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let receiver = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: receiver.path, contents: receiver.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/ranges/IntRangeFixture.kt", contents: Data("""
        package kotlin.ranges
        class IntRange
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/SubstringRangeFixture.kt", contents: Data("""
        package kotlin.text
        fun String.substring(range: IntRange): String = this
        fun CharSequence.substring(range: IntRange): String = "sequence"
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringSubstringRangeResolution", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var receiverTypes: [TypeID] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "substring" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let fq = symbol.fqName.map(context.interner.resolve)
                #expect(fq == (receiverTypes.count == 3 ? ["lexical", "substring"] : ["kotlin", "text", "substring"]))
                receiverTypes.append(try #require(signature.receiverType))
            default:
                continue
            }
        }
        #expect(receiverTypes.count == 5)
        #expect(receiverTypes.prefix(4).allSatisfy { $0 == sema.types.stringType })
        #expect(receiverTypes.last != sema.types.stringType)
    }
}
