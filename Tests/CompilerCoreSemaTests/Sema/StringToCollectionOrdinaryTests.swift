import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport
@Suite
struct StringToCollectionOrdinaryTests {
    @Test(arguments: [false, true])
    func typedAndUntypedDestinationUseOrdinaryResolution(nested: Bool) throws {
        let source = """
        fun String.toCollection(value: Int): String = "lexical"
        fun user(s: String?): String? = s?.toCollection(2)
        fun typed(s: String, chars: CharSequence, d: MutableList<Char>, any: MutableList<Any>): MutableList<Char> {
            val copy: MutableList<Any> = chars.toCollection(any)
            val result: MutableList<Char> = s.toCollection(d)
            return result
        }
        """ + (nested ? """
        \nfun nested(chars: CharSequence): Char {
            val inferred = chars.toCollection(makeDestination())
            return inferred[0]
        }
        fun expected(chars: CharSequence): MutableList<Any> = chars.toCollection(makeDestination())
        """ : "")
        let manager = SourceManager()
        let path = "string-to-collection.kt"
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/collections/Destination.kt", contents: Data("""
        package kotlin.collections
        interface MutableCollection<E> { fun add(value: E): Boolean }
        interface MutableList<E> : MutableCollection<E> { operator fun get(index: Int): E }
        external fun <T> makeDestination(): MutableList<T>
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/ToCollection.kt", contents: Data("""
        package kotlin.text
        fun <C : MutableCollection<in Char>> CharSequence.toCollection(destination: C): C = destination
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringToCollectionOrdinary", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [[String]] = []
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "toCollection" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                names.append(symbol.fqName.map(context.interner.resolve))
            default:
                continue
            }
        }
        let kotlin = ["kotlin", "text", "toCollection"]
        #expect(names == [["toCollection"], kotlin, kotlin] + (nested ? [kotlin, kotlin] : []))
    }
}
