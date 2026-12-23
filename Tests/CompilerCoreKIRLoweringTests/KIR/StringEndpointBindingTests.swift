import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringEndpointBindingTests {
    @Test(arguments: [false, true])
    func endpointsKeepTheirSelectedKotlinDeclaration(userExtension: Bool) throws {
        let path = "string-endpoints.kt"
        let manager = SourceManager()
        let source = userExtension
            ? """
            package custom
            fun String.first(): Int = 101
            fun String.last(): Int = 102
            fun String.single(): Int = 103
            fun head(value: String): Int = value.first()
            fun tail(value: String): Int = value.last()
            fun only(value: String): Int = value.single()
            fun optionalHead(value: String?): Int? = value?.first()
            """
            : """
            fun head(value: String): Char = value.first()
            fun tail(value: CharSequence): Char = value.last()
            fun only(value: String): Char = value.single()
            fun optionalHead(value: String?): Char? = value?.first()
            """
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        for relativePath in ["text/StringQuery.kt", "CharSequence.kt"] {
            let input = try #require(bundled.first { $0.path == "__bundled_kotlin/\(relativePath)" })
            _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
        }
        // Supply just the unrelated dependencies of StringQuery.kt; use its actual declarations above.
        _ = manager.addFile(path: "__bundled_kotlin/text/QueryFixtureEmpty.kt", contents: Data("""
        package kotlin.text
        fun CharSequence.isEmpty(): Boolean = length == 0
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/QueryFixtureExceptions.kt", contents: Data("""
        package kotlin
        import kotlin.internal.KsSymbolName

        @KsSymbolName("__kk_no_such_element_exception_new_message")
        external fun NoSuchElementException(message: String): Throwable

        @KsSymbolName("__kk_illegal_argument_exception_new_message")
        external fun IllegalArgumentException(message: String): Throwable
        """.utf8), origin: .bundledStdlib)

        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringEndpointBindingTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (caller, method) in [("head", "first"), ("tail", "last"), ("only", "single"), ("optionalHead", "first")] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(caller) else { return nil }
                return function
            }.first)
            let expected = (userExtension ? ["custom", method] : ["kotlin", "text", method]).map(context.interner.intern)
            let boundCalls = function.body.filter { instruction in
                guard case let .call(symbol?, _, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return sema.symbols.symbol(symbol)?.fqName == expected && arguments.count == 1 && canThrow
            }
            #expect(boundCalls.count == 1)
        }
    }

    @Test
    func bootstrapDoesNotInventEndpointDeclarations() throws {
        let path = "missing-string-endpoints.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        fun head(value: String): Char = value.first()
        fun tail(value: String): Char = value.last()
        fun only(value: String): Char = value.single()
        """.utf8))
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringEndpointBootstrap", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        let unresolved = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }
        #expect(unresolved.count == 3)
        for name in ["first", "last", "single"] {
            #expect(unresolved.contains { $0.message.contains("'\(name)'") })
        }
    }
}
