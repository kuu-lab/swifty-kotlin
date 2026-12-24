@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapTransformDeclarationTests {
    @Test
    func declaredMapEntryTransformPreservesDeclaredTypeParameters() throws {
        let context = try kirContext(from: """
        import kotlin.collections.mapKeys as keysThroughAlias

        fun keys(values: Map<out Number, String>): Map<String, String> =
            values.keysThroughAlias<Number, String, String>(transform = { entry -> entry.key.toString() })
        fun values(values: Map<out Number, String>): Map<Number, Int?> =
            values.mapValues(transform = { (key, value) -> if (key.toInt() > 0) value.length else null })
        fun safe(values: Map<Int, String>?, transform: (Map.Entry<Int, String>) -> Int): Map<Int, Int>? =
            values?.mapValues(transform = transform)
        fun Map<Int, String>.mapValues(local: String): String = local
        fun lexical(values: Map<Int, String>): String = values.mapValues(local = "user")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["mapValues", "keysThroughAlias"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 4)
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
            #expect(binding.parameterMapping == [0: 0])
            if arguments[0].label.map(context.interner.resolve) == "local" {
                #expect(symbol.fqName.map(context.interner.resolve) == ["mapValues"])
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(symbol.fqName.dropLast().map(context.interner.resolve) == ["kotlin", "collections"])
            #expect(signature.typeParameterSymbols.count == 3)
            #expect(binding.substitutedTypeArguments.count == 3)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
        }
    }

    @Test
    func wrongLabelsAreRejected() throws {
        _ = try semaContext(from: """
        fun bad(values: Map<Int, String>) = values.mapValues(typo = { 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateMapTransforms() throws {
        _ = try semaContext(from: [
            "package kotlin.collections\ninterface Map<K, V>",
            "fun missing(values: Map<Int, String>) = values.mapKeys { 1 }",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}

extension MapTransformDeclarationTests {
    private var namedObservationDeclarations: String {
        """
        package kotlin.collections
        interface Map<K, out V> {
            interface Entry<out K, out V>
        }
        interface MutableMap<K, V> : Map<K, V>
        fun <K, V, M : Map<out K, V>> M.onEach(action: (Map.Entry<K, V>) -> Unit): M = this
        fun <K, V, M : Map<out K, V>> M.onEachIndexed(action: (Int, Map.Entry<K, V>) -> Unit): M = this
        """
    }

    @Test(arguments: ["Map", "MutableMap", "Dict"])
    func rejectsNamedObservationCallbacksWithIncompatibleTypes(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        interface Dict<K, V> : Map<K, V>
        fun wrongElement(xs: \(receiver)<Int, String>, f: (String) -> Unit) = xs.onEach(f)
        fun wrongIndexedElement(xs: \(receiver)<Int, String>, f: (Int, String) -> Unit) = xs.onEachIndexed(f)
        fun wrongArity(xs: \(receiver)<Int, String>, f: (Int, Map.Entry<Int, String>) -> Unit) = xs.onEach(f)
        fun wrongIndexedArity(xs: \(receiver)<Int, String>, f: (Map.Entry<Int, String>) -> Unit) = xs.onEachIndexed(f)
        fun wrongReturn(xs: \(receiver)<Int, String>, f: (Map.Entry<Int, String>) -> Int) = xs.onEach(f)
        fun wrongIndexedReturn(xs: \(receiver)<Int, String>, f: (Int, Map.Entry<Int, String>) -> Int) = xs.onEachIndexed(f)
        """], expecting: [.error(count: 6)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 6)
    }

    @Test(arguments: ["Map", "MutableMap", "Dict"])
    func namedObservationCallbacksPreserveMapReturnType(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        package probe
        interface Dict<K, V> : Map<K, V>
        fun direct(xs: \(receiver)<Int, String>, f: (Map.Entry<Int, String>) -> Unit): \(receiver)<Int, String> = xs.onEach(f)
        fun directIndexed(xs: \(receiver)<Int, String>, f: (Int, Map.Entry<Int, String>) -> Unit): \(receiver)<Int, String> = xs.onEachIndexed(f)
        fun wide(xs: \(receiver)<Int, String>, f: (Any) -> Unit): \(receiver)<Int, String> = xs.onEach(f)
        fun wideIndexed(xs: \(receiver)<Int, String>, f: (Int, Any) -> Unit): \(receiver)<Int, String> = xs.onEachIndexed(f)
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for name in ["onEach", "onEachIndexed"] {
            #expect(selected.filter { $0 == ["kotlin", "collections", name] }.count == 2)
        }
    }

    @Test(arguments: ["Map", "MutableMap", "Dict"])
    func namedObservationCallbacksKeepLexicalOverloads(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        package probe
        interface Dict<K, V> : Map<K, V>
        fun \(receiver)<Int, String>.onEach(action: (String) -> Unit): String = "lexical"
        fun \(receiver)<Int, String>.onEachIndexed(action: (Int, String) -> Unit): String = "indexed"
        fun lexical(xs: \(receiver)<Int, String>, f: (String) -> Unit): String = xs.onEach(f)
        fun lexicalIndexed(xs: \(receiver)<Int, String>, f: (Int, String) -> Unit): String = xs.onEachIndexed(f)
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for name in ["onEach", "onEachIndexed"] {
            #expect(selected.filter { $0 == ["probe", name] }.count == 1)
        }
    }
    @Test(arguments: ["Map", "MutableMap"])
    func contextualObservationCallbacksKeepExistingBinding(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        fun direct(xs: \(receiver)<Int, String>): \(receiver)<Int, String> = xs.onEach { _: Map.Entry<Int, String> -> }
        fun indexed(xs: \(receiver)<Int, String>): \(receiver)<Int, String> = xs.onEachIndexed { _, _ -> }
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for name in ["onEach", "onEachIndexed"] {
            #expect(selected.filter { $0 == ["kotlin", "collections", name] }.count == 1)
        }
    }
}
