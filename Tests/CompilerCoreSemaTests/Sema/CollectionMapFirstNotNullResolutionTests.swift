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

@Suite
struct FirstNotNullCollectionDeclarationTests {
    @Test
    func declaredTransformsRespectNamedArgumentsAndAliases() throws {
        let context = try kirContext(from: """
        import kotlin.collections.firstNotNullOf as imported
        import kotlin.collections.firstNotNullOf
        fun iterable(values: Iterable<Int>, transform: (Int) -> String?): String? =
            values.firstNotNullOfOrNull(transform = transform)
        fun list(values: List<Int>): String =
            values.imported<Int, String>(transform = { if (it > 0) it.toString() else null })
        fun sequence(values: Sequence<Int>?): String? =
            values?.firstNotNullOf(transform = { if (it > 0) it.toString() else null })
        fun array(values: Array<Int>, transform: (Int) -> String?): String? =
            values.firstNotNullOfOrNull(transform = transform)
        fun map(values: Map<Int, String>): String? =
            values.firstNotNullOfOrNull(transform = { if (it.key > 0) it.value else null })
        fun List<Int>.firstNotNullOf(sentinel: String): String = sentinel
        fun lexical(values: List<Int>): String = values.firstNotNullOf(sentinel = "own")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["firstNotNullOf", "firstNotNullOfOrNull", "imported"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 6)
        for call in calls {
            let arguments: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
                arguments = args
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let label = arguments[0].label.map(context.interner.resolve)
            #expect(binding.parameterMapping == [0: 0])
            if label == "sentinel" {
                #expect(symbol.fqName.map(context.interner.resolve) == ["firstNotNullOf"])
            } else {
                #expect(symbol.fqName.first.map(context.interner.resolve) == "kotlin")
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                #expect(binding.substitutedTypeArguments.last == sema.types.stringType)
            }
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
        }
    }

    @Test
    func wrongLabelsDoNotTriggerCollectionRescue() throws {
        _ = try semaContext(from: """
        fun bad(values: List<Int>) = values.firstNotNullOfOrNull(other = { n: Int -> n.toString() })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateFirstNotNullOf() throws {
        _ = try semaContext(from: """
        fun absent(values: List<Int>) = values.firstNotNullOf { n: Int -> n.toString() }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}
