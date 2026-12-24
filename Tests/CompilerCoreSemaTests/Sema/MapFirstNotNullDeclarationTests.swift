@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapFirstNotNullDeclarationTests {
    @Test
    func jvmSelectorsBindToSharedInlineDeclarations() throws {
        let context = makeContextFromSource("""
        import kotlin.collections.firstNotNullOf as chosen
        fun first(values: Map<out Number, String?>): String =
            values.firstNotNullOf(transform = { it.value })
        fun nullable(values: Map<Int, String?>): String? =
            values.firstNotNullOfOrNull { it.value }
        fun safe(values: Map<Int, String?>?): String? =
            values?.firstNotNullOf { it.value }
        fun alias(values: Map<Int, String?>): String =
            values.chosen { it.value }
        """, emit: .jvmClass, includeStdlib: true)
        try JVMPreparationPhase().run(context)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let names = Set(["firstNotNullOf", "firstNotNullOfOrNull", "chosen"].map(context.interner.intern))
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return names.contains(name)
            default:
                return false
            }
        }
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let name = context.interner.resolve(symbol.name)
            #expect(["firstNotNullOf", "firstNotNullOfOrNull"].contains(name))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "collections", name])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            let site = try #require(symbol.declSite)
            #expect(context.sourceManager.path(of: site.start.file) == "<kswiftk-jvm>/map-first-not-null.kt")
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.last == sema.types.stringType)
            #expect(sema.symbols.annotations(for: binding.chosenCallee).contains {
                KnownCompilerAnnotation.inlineOnly.matches($0.annotationFQName)
            })
        }
    }

    @Test
    func absentSelectorsDoNotInventMapMembers() throws {
        _ = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        fun first(values: Map<Int, String?>) = values.firstNotNullOf { "value" }
        fun nullable(values: Map<Int, String?>) = values.firstNotNullOfOrNull { "value" }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "'firstNotNullOf'"),
            .error("KSWIFTK-SEMA-0024", containing: "'firstNotNullOfOrNull'"),
        ], includeStdlib: false)
    }

    @Test
    func lexicalSelectorStillResolvesWithoutStdlib() throws {
        let context = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        fun lexical(values: Map<Int, String?>): String {
            fun Map<Int, String?>.firstNotNullOf(marker: String): String = marker
            return values.firstNotNullOf(marker = "lexical")
        }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = memberCallExprIDs(
            named: "firstNotNullOf", in: ast, path: context.inputPath(), ctx: context, interner: context.interner
        )
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(calls.count == 1)
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName.last == context.interner.intern("firstNotNullOf"))
        let declaration = try #require(symbol.declSite)
        #expect(context.sourceManager.path(of: declaration.start.file) == context.inputPath())
        #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
    }
}
