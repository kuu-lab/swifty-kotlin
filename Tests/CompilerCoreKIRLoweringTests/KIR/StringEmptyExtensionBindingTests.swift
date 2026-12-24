import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringEmptyExtensionBindingTests {
    @Test(arguments: [false, true])
    func declaredHelpersKeepTheirKotlinBody(lexical: Bool) throws {
        let path = "string-empty-user.kt"
        let manager = SourceManager()
        let source = lexical
            ? """
            package user
            fun String.ifEmpty(defaultValue: () -> Int): Int = 100 + defaultValue()
            fun CharSequence.ifBlank(defaultValue: () -> Int): Int = 200 + defaultValue()
            fun direct(value: String): Int = value.ifEmpty { 41 }
            fun safe(value: String?): Int? = value?.ifEmpty { 42 }
            fun viaSequence(value: CharSequence): Int = value.ifBlank { 43 }
            """
            : """
            fun direct(value: String): Any = value.ifEmpty { 41 }
            fun safe(value: String?): Any? = value?.ifEmpty { 42 }
            fun viaSequence(value: CharSequence): Any = value.ifBlank { 43 }
            """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        // The same receiver/result bounds as StringEmptyBlankLines.kt, without
        // building its unrelated collection and text dependencies.
        let inputs = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(inputs.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/EmptyTestFixture.kt", contents: Data("""
        package kotlin.text
        fun <C, R> C.ifEmpty(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
        fun <C, R> C.ifBlank(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringEmptyExtensionBinding", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (caller, callee) in [("direct", "ifEmpty"), ("safe", "ifEmpty"), ("viaSequence", "ifBlank")] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(caller) else { return nil }
                return function
            }.first)
            let calls = function.body.compactMap { instruction -> [String]? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      let calleeInfo = sema.symbols.symbol(symbol),
                      calleeInfo.name == context.interner.intern(callee) else { return nil }
                return calleeInfo.fqName.map(context.interner.resolve)
            }
            #expect(calls == [lexical ? ["user", callee] : ["kotlin", "text", callee]])
        }
    }
}
