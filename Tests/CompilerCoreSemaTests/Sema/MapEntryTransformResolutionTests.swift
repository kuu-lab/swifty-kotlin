@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapKeyValueFilterDeclarationTests {
    @Test
    func declaredFiltersPreserveProjectedTypesAndPredicateParameters() throws {
        let context = try kirContext(from: """
        import kotlin.collections.filterKeys as keysThroughAlias
        fun keys(values: Map<out Number, String?>): Map<Number, String?> =
            values.keysThroughAlias<Number, String?>(predicate = { key: Number -> key.toInt() > 0 })
        fun values(values: Map<out Number, String?>, keep: (String?) -> Boolean): Map<Number, String?> =
            values.filterValues(predicate = keep)
        fun safe(values: Map<Int, String?>?): Map<Int, String?>? =
            values?.filterValues(predicate = { it == null })
        fun Map<Int, String?>.filterValues(local: String): String = local
        fun lexical(values: Map<Int, String?>): String = values.filterValues(local = "user")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["filterValues", "keysThroughAlias"].contains(context.interner.resolve(name))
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
                #expect(symbol.fqName.map(context.interner.resolve) == ["filterValues"])
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(symbol.fqName.dropLast().map(context.interner.resolve) == ["kotlin", "collections"])
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
        }
    }

    @Test
    func wrongLabelsAreRejected() throws {
        _ = try semaContext(from: """
        fun bad(values: Map<Int, String>) = values.filterValues(typo = { true })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateMapFilters() throws {
        _ = try semaContext(from: [
            "package kotlin.collections\ninterface Map<K, V>",
            "fun missing(values: Map<Int, String>) = values.filterValues { true }",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}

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
            if case .safeMemberCall = ast.arena.expr(call) {
                #expect(binding.substitutedTypeArguments == [
                    sema.types.intType, sema.types.stringType, sema.types.intType,
                ])
            }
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

@Suite
struct MapEntryMapDeclarationTests {
    @Test
    func mapReceiverBindsDeclaredEntryCallbackWithoutChangingOtherReceivers() throws {
        let context = try kirContext(from: """
        import kotlin.collections.map as entriesThroughAlias
        import kotlin.collections.map

        fun projected(values: Map<out Number, String?>): List<Int?> =
            values.map(transform = { (key, value) -> if (key.toInt() > 0) value?.length else null })
        fun aliased(values: Map<out Number, String?>): List<String> =
            values.entriesThroughAlias<Number, String?, String>(transform = { it.key.toString() })
        fun safe(values: Map<Int, String>?): List<String>? =
            values?.map(transform = { it.value })

        fun Map<Int, String>.map(label: String): String = label
        fun lexical(values: Map<Int, String>): String = values.map(label = "user")
        fun list(values: List<Int>): List<String> = values.map { it.toString() }
        fun iterable(values: Iterable<Int>): List<String> = values.map { it.toString() }
        fun sequence(values: Sequence<Int>): Sequence<String> = values.map { it.toString() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let map = try #require(context.symbol("kotlin.collections.Map"))
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["map", "entriesThroughAlias"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 7)
        var mapCalls = 0
        for call in calls {
            let arguments: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
                arguments = args
            default:
                continue
            }
            guard let label = arguments[0].label.map(context.interner.resolve) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if label == "label" {
                #expect(symbol.fqName.map(context.interner.resolve) == ["map"])
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared Map receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == map)
            #expect(signature.typeParameterSymbols.count == 3)
            #expect(binding.substitutedTypeArguments.count == 3)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
            mapCalls += 1
        }
        #expect(mapCalls == 3)
    }

    @Test
    func wrongMapLabelIsRejected() throws {
        _ = try semaContext(from: """
        fun invalid(values: Map<Int, String>) = values.map(typo = { 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateMapMap() throws {
        _ = try semaContext(from: [
            "package kotlin.collections\ninterface Map<K, V>",
            "fun missing(values: Map<Int, String>) = values.map { 1 }",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 1)])
    }
}

extension MapTransformDeclarationTests {
    private var namedObservationDeclarations: String {
        """
        package kotlin.collections
        interface Map<K, out V> {
            interface Entry<out K, out V> { val key: K }
        }
        interface MutableMap<K, V> : Map<K, V>
        inline fun <K, V, M : Map<out K, V>> M.onEach(action: (Map.Entry<K, V>) -> Unit): M = this
        inline fun <K, V, M : Map<out K, V>> M.onEachIndexed(action: (Int, Map.Entry<K, V>) -> Unit): M = this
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

extension MapTransformDeclarationTests {
    @Test(arguments: ["Map", "MutableMap", "Dict"])
    func declaredObservationInfersContextAndCallableReferences(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        interface Dict<K, V> : Map<K, V>
        fun consumeEntry(v: Map.Entry<Int, String>) { val key: Int = v.key }
        fun consumeIndexedEntry(i: Int, v: Map.Entry<Int, String>) { val key: Int = i + v.key }
        fun typed(v: \(receiver)<Int, String>): \(receiver)<Int, String> =
            v.onEach { x: Map.Entry<Int, String> -> val key: Int = x.key }
        fun implicit(v: \(receiver)<Int, String>): \(receiver)<Int, String> =
            v.onEachIndexed { i, x -> val key: Int = i + x.key }
        fun reference(v: \(receiver)<Int, String>): \(receiver)<Int, String> = v.onEach(::consumeEntry)
        fun indexedReference(v: \(receiver)<Int, String>): \(receiver)<Int, String> = v.onEachIndexed(::consumeIndexedEntry)
        fun escape(v: \(receiver)<Int, String>): Int { v.onEach { if (it.key > 0) return it.key }; return -1 }
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding -> SemanticSymbol? in
            guard sema.symbols.isSourceBackedSymbol(binding.chosenCallee) else { return nil }
            return sema.symbols.symbol(binding.chosenCallee)
        }
        for (name, count) in [("onEach", 3), ("onEachIndexed", 2)] {
            let matches = selected.filter { $0.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name] }
            #expect(matches.count == count)
            #expect(matches.allSatisfy { $0.flags.contains(.inlineFunction) })
        }
    }

    @Test func declaredObservationRejectsInvalidContextAndReferences() throws {
        _ = try semaContext(from: [namedObservationDeclarations, """
        interface Dict<K, V> : Map<K, V>
        fun badEntry(e: String) {}
        fun badIndex(i: Int, e: String) {}
        fun wrongType(v: Dict<Int, String>) = v.onEach { entry: String -> val s: String = entry }
        fun wrongArity(v: Map<Int, String>) = v.onEachIndexed { entry -> }
        fun wrongRef(v: MutableMap<Int, String>) = v.onEach(::badEntry)
        fun wrongIndexedRef(v: Dict<Int, String>) = v.onEachIndexed(::badIndex)
        fun wrongSafe(v: Map<Int, String>?, f: (String) -> Unit) = v?.onEach(f)
        fun wrongSafeArity(v: Map<Int, String>?, f: (Map.Entry<Int, String>, Int) -> Unit) = v?.onEach(f)
        fun wrongLabel(v: Map<Int, String>?, f: (Map.Entry<Int, String>) -> Unit) = v?.onEach(wrong = f)
        fun badFactory(f: (String) -> Unit): (String) -> Unit = f
        fun wrongFactory(v: Map<Int, String>, f: (String) -> Unit) = v.onEach(badFactory(f))
        """], expecting: [.error(count: 8)], includeStdlib: false)
    }
    @Test func safeObservationKeepsNullableReceiverBinding() throws {
        _ = try semaContext(from: [namedObservationDeclarations, """
        fun safe(v: Map<Int, String>?): Map<Int, String>? = v?.onEach { x -> val n: Int = x.key }
        fun indexed(v: MutableMap<Int, String>?): MutableMap<Int, String>? =
            v?.onEachIndexed { i, x -> val n: Int = i + x.key }
        fun factory(f: (Map.Entry<Int, String>) -> Unit): (Map.Entry<Int, String>) -> Unit = f
        fun safeFactory(v: Map<Int, String>?, f: (Map.Entry<Int, String>) -> Unit): Map<Int, String>? =
            v?.onEach(factory(f))
        """], includeStdlib: false)
    }

}
