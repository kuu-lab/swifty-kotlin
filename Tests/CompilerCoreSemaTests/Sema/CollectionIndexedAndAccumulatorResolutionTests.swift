@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionIndexedHOFResolutionTests {
    @Test func derivesIndexAndNestedElementTypesFromSourceDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(items: Iterable<List<String?>>, list: List<String?>) {
            val mapped: List<String?> = items.mapIndexed { index, values -> values[index] }
            val mappedNonNull: List<Int> = list.mapIndexedNotNull { index, value -> value?.length?.plus(index) }
            val filtered: List<List<String?>> = items.filterIndexed { index, values -> values.size > index }
            items.forEachIndexed { index, values -> println(values[index]) }
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = ["mapIndexed", "mapIndexedNotNull", "filterIndexed", "forEachIndexed"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return names.contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == names.count)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test func rejectsIndexedPredicateReturningInt() throws {
        _ = try semaContext(from: """
        fun probe(items: List<Int>) = items.filterIndexed { index, value -> index + value }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["(String,Int,Int)->Int", "(Int,Int,Int)->String", "(Int,String,Int)->Int", "Int"])
    func sequenceFoldIndexedRequiresApplicableNamedOperation(operation: String) throws {
        _ = try semaContext(from: """
            fun invalid(xs:Sequence<Int>, f:\(operation)) = xs.foldIndexed(0,f)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func sequenceFoldIndexedPreservesAccumulatorAndLexicalSelection() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Sequence<Int>.foldIndexed(initial:Int, f:(String,Int,Int)->Int):String = "own:" + f("abc",initial,2)
            fun Sequence<Int>.foldIndexed(initial:Int, f:Int):String = "scalar:" + f
            fun a(xs:Sequence<Int>, f:(Int,Int,Int)->Int):Int = xs.foldIndexed(0,f)
            fun b(xs:Sequence<Int>, f:(String,Int,Int)->Int):String = xs.foldIndexed(0,f)
            fun c(xs:Sequence<Int>, f:(Int,Any,Int)->Any) = xs.foldIndexed(0,f)
            fun d(xs:Sequence<Int>, f:Int):String = xs.foldIndexed(0,f)
            fun e(xs:Sequence<Int>, initial:String, f:(Int,String,Int)->String):String = xs.foldIndexed(initial,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "foldIndexed"
        }
        var targets: [String] = []
        var results: [TypeID] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            results.append(try #require(sema.bindings.exprType(for: call)))
        }
        #expect(targets.sorted() == [
            "kotlin.sequences.foldIndexed", "kotlin.sequences.foldIndexed", "kotlin.sequences.foldIndexed",
            "probe.foldIndexed", "probe.foldIndexed",
        ])
        #expect(results.contains(sema.types.anyType))
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, f: (Int,Int)->String) = xs.zipWithNext<String,String>(f)",
        "fun invalid(xs: Sequence<Int>, f: (Int,Int)->String) = xs.zipWithNext<Int,Int>(f)",
    ])
    func rejectsInapplicableExplicitZipTransformTypes(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func bareZipTransformExcessTypeArgumentsRequireApplicableDeclaration() throws {
        _ = try semaContext(from: """
            fun listBad(xs: List<Int>, f: (Int, Int) -> String): Any? =
                xs.zipWithNext<Int, String, Int>(f)
            fun sequenceBad(xs: Sequence<Int>, f: (Int, Int) -> String): Any? =
                xs.zipWithNext<Int, String, Int>(f)
            fun safeBad(xs: List<Int>?, f: (Int, Int) -> String): Any? =
                xs?.zipWithNext<Int, String, Int>(f)
            """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)])

        let ctx = try semaContext(from: """
            package probe
            fun <T, R, S> List<T>.zipWithNext(transform: (T, T) -> R): String = "list"
            fun <T, R, S> Sequence<T>.zipWithNext(transform: (T, T) -> R): String = "sequence"
            fun listOwn(xs: List<Int>, f: (Int, Int) -> String): String =
                xs.zipWithNext<Int, String, Int>(f)
            fun sequenceOwn(xs: Sequence<Int>, f: (Int, Int) -> String): String =
                xs.zipWithNext<Int, String, Int>(f)
            fun safeOwn(xs: List<Int>?, f: (Int, Int) -> String): String? =
                xs?.zipWithNext<Int, String, Int>(f)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "zipWithNext"
            default:
                return false
            }
        }
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", "zipWithNext"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments == [
                sema.types.intType, sema.types.stringType, sema.types.intType,
            ])
        }

        // Retain the existing bare two-type-argument bootstrap path.
        _ = try semaContext(from: """
            fun listPair(xs: List<Int>, f: (Int, Int) -> String): Any? =
                xs.zipWithNext<Int, String>(f)
            fun sequencePair(xs: Sequence<Int>, f: (Int, Int) -> String): Any? =
                xs.zipWithNext<Int, String>(f)
            """)
    }

    @Test func explicitZipTransformFunctionValuesBindSourceDeclarations() throws {
        let ctx = try semaContext(from: """
            fun eager(xs: List<Int>, f: (Int,Int)->String): List<String> =
                xs.zipWithNext<Int,String>(f)
            fun lazy(xs: Sequence<Int>, f: (Int,Int)->String): Sequence<String> =
                xs.zipWithNext<Int,String>(f)
            fun combine(a: Int, b: Int): String = (a + b).toString()
            fun eagerLambda(xs: List<Int>): List<String> =
                xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun lazyLambda(xs: Sequence<Int>): Sequence<String> =
                xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun eagerReference(xs: List<Int>): List<String> =
                xs.zipWithNext<Int,String>(::combine)
            fun lazyReference(xs: Sequence<Int>): Sequence<String> =
                xs.zipWithNext<Int,String>(::combine)
            fun collectionValue(xs: Collection<Int>, f: (Int,Int)->String): List<String> =
                xs.zipWithNext<Int,String>(f)
            fun setValue(xs: Set<Int>, f: (Int,Int)->String): List<String> =
                xs.zipWithNext<Int,String>(f)
            fun collectionLambda(xs: Collection<Int>): List<String> =
                xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun setLambda(xs: Set<Int>): List<String> =
                xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun collectionReference(xs: Collection<Int>): List<String> =
                xs.zipWithNext<Int,String>(::combine)
            fun setReference(xs: Set<Int>): List<String> =
                xs.zipWithNext<Int,String>(::combine)
            fun mutableListValue(xs: MutableList<Int>, f: (Int,Int)->String): List<String> = xs.zipWithNext<Int,String>(f)
            fun mutableListLambda(xs: MutableList<Int>): List<String> = xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun mutableListReference(xs: MutableList<Int>): List<String> = xs.zipWithNext<Int,String>(::combine)
            fun badMutableList(badValues: MutableList<Int>, f: (Int,Int)->String) = badValues.zipWithNext<Int,String,Int>(f)
            fun mutableSetValue(xs: MutableSet<Int>, f: (Int,Int)->String): List<String> = xs.zipWithNext<Int,String>(f)
            fun mutableSetLambda(xs: MutableSet<Int>): List<String> = xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun mutableSetReference(xs: MutableSet<Int>): List<String> = xs.zipWithNext<Int,String>(::combine)
            fun badMutableSet(badValues: MutableSet<Int>, f: (Int,Int)->String) = badValues.zipWithNext<Int,String,Int>(f)
            fun mutableCollectionValue(xs: MutableCollection<Int>, f: (Int,Int)->String): List<String> = xs.zipWithNext<Int,String>(f)
            fun mutableCollectionLambda(xs: MutableCollection<Int>): List<String> = xs.zipWithNext<Int,String> { a, b -> combine(a, b) }
            fun mutableCollectionReference(xs: MutableCollection<Int>): List<String> = xs.zipWithNext<Int,String>(::combine)
            fun badMutableCollection(badValues: MutableCollection<Int>, f: (Int,Int)->String) = badValues.zipWithNext<Int,String,Int>(f)
            fun badCollection(badValues: Collection<Int>, f: (Int,Int)->String) =
                badValues.zipWithNext<Int,String,Int>(f)
            fun badSet(badValues: Set<Int>, f: (Int,Int)->String) =
                badValues.zipWithNext<Int,String,Int>(f)
            fun badEager(badValues: List<Int>, f: (Int,Int)->String) =
                badValues.zipWithNext<Int,String,Int>(f)
            fun badLazy(badValues: Sequence<Int>, f: (Int,Int)->String) =
                badValues.zipWithNext<Int,String,Int>(f)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "zipWithNext"
        }
        var names: [String] = []
        var invalidRanges: [SourceRange] = []
        for call in calls {
            if case let .memberCall(receiver, _, _, _, range) = ast.arena.expr(call),
               case let .nameRef(name, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(name) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0062"].contains(error.code)
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(invalidRanges.count == 7)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
        #expect(names.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "kotlin.sequences.zipWithNext", "kotlin.sequences.zipWithNext",
        ])
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>) = xs.zipWithNext(1)",
        "fun invalid(xs: Sequence<Int>) = xs.zipWithNext(1)",
        "fun invalid(xs: Set<Int>) = xs.zipWithNext(1)",
    ])
    func rejectsScalarZipTransform(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func zipTransformPreservesFunctionValuesAndLexicalScalarOverloads() throws {
        let ctx = try semaContext(from: """
            package probe
            class Pair<A, B>(val a: A, val b: B)
            fun List<Int>.zipWithNext(a: Int): String = "list:" + a
            fun Sequence<Int>.zipWithNext(a: Int): String = "seq:" + a
            fun Set<Int>.zipWithNext(a: Int): String = "set:" + a
            fun a(xs: List<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun b(xs: Sequence<Int>, f:(Int,Int)->Int): Sequence<Int> = xs.zipWithNext(f)
            fun c(xs: Set<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun l(xs:List<Int>): String = xs.zipWithNext(3)
            fun s(xs:Sequence<Int>): String = xs.zipWithNext(4)
            fun e(xs:Set<Int>): String = xs.zipWithNext(5)
            fun pairList(xs: List<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairMutableList(xs: MutableList<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairSet(xs: Set<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairMutableSet(xs: MutableSet<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairCollection(xs: Collection<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairMutableCollection(xs: MutableCollection<Int>): List<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun pairSequence(xs: Sequence<Int>): Sequence<kotlin.Pair<Int,Int>> = xs.zipWithNext()
            fun safePairList(xs: List<Int>?): List<kotlin.Pair<Int,Int>>? = xs?.zipWithNext()
            fun safePairSequence(xs: Sequence<Int>?): Sequence<kotlin.Pair<Int,Int>>? = xs?.zipWithNext()
            fun nullablePair(xs: List<Int?>): List<kotlin.Pair<Int?,Int?>> = xs.zipWithNext()
            fun explicitPair(xs: Sequence<Int>): Sequence<kotlin.Pair<Int,Int>> = xs.zipWithNext<Int>()
            fun wrongPair(xs: List<Int>): List<Pair<Int,Int>> = xs.zipWithNext()
            fun localPair(xs: List<Int>): String {
                fun List<Int>.zipWithNext(): String = "own"
                return xs.zipWithNext()
            }
            """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "zipWithNext"
            default:
                return false
            }
        }
        var names: [String] = []
        var pairNames: [String] = []
        var lexicalPairs = 0
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let target = callee.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if !signature.parameterTypes.isEmpty {
                names.append(target)
                continue
            }
            let result = try #require(sema.bindings.exprType(for: call))
            if callee.flags.contains(.localFunction) {
                #expect(result == sema.types.stringType)
                lexicalPairs += 1
                continue
            }
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
            let element = try #require(binding.substitutedTypeArguments.first)
            #expect(element == sema.types.intType || element == sema.types.makeNullable(sema.types.intType))
            let isSafe = if case .safeMemberCall = ast.arena.expr(call) { true } else { false }
            let parameter = try #require(signature.typeParameterSymbols.first)
            let variable = TypeVarID(rawValue: 0)
            let declaredResult = sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: [variable: element],
                typeVarBySymbol: [parameter: variable]
            )
            #expect(result == (isSafe ? sema.types.makeNullable(declaredResult) : declaredResult))
            guard case let .classType(outer) = sema.types.kind(of: sema.types.makeNonNullable(result)),
                  case let .invariant(pair)? = outer.args.first,
                  case let .classType(pairType) = sema.types.kind(of: pair)
            else {
                Issue.record("Expected the declared nested Pair result, got \(sema.types.renderType(result))")
                continue
            }
            #expect(sema.symbols.symbol(pairType.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Pair"])
            #expect(pairType.args == [.invariant(element), .invariant(element)])
            pairNames.append(target)
        }
        #expect(names.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
        #expect(pairNames.filter { $0 == "kotlin.collections.zipWithNext" }.count == 9)
        #expect(pairNames.filter { $0 == "kotlin.sequences.zipWithNext" }.count == 3)
        #expect(lexicalPairs == 1)
        #expect(ctx.errorDiagnostics.count == 1)
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, f:(Int)->Int) = xs.zipWithNext(f)",
        "fun invalid(xs: Sequence<Int>, f:(String,Int)->Int) = xs.zipWithNext(f)",
        "fun invalid(xs: Set<Int>, f:(Int,Int,Int)->Int) = xs.zipWithNext(f)",
    ])
    func rejectsInapplicableZipTransformFunctionValues(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func zipTransformFunctionValuesResolveAgainstParameterTypes() throws {
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.zipWithNext(f: (Int)->Int): String = "list:" + f(3)
            fun Sequence<Int>.zipWithNext(f: (String,Int)->Int): String = "seq:" + f("s",4)
            fun Set<Int>.zipWithNext(f: (Int,Int,Int)->Int): String = "set:" + f(1,2,3)
            fun a(xs: List<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun b(xs: Sequence<Int>, f:(Int,Int)->Int): Sequence<Int> = xs.zipWithNext(f)
            fun c(xs: Set<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun l(xs: List<Int>, f:(Int)->Int): String = xs.zipWithNext(f)
            fun s(xs: Sequence<Int>, f:(String,Int)->Int): String = xs.zipWithNext(f)
            fun e(xs: Set<Int>, f:(Int,Int,Int)->Int): String = xs.zipWithNext(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "zipWithNext"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
    }
}

@Suite
struct WithIndexDeclarationResolutionTests {
    @Test
    func declarationsPreserveIndexedElementAndResultTypes() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): Iterable<IndexedValue<Int>> = value.withIndex()
        fun iterable(value: Iterable<String>): Iterable<IndexedValue<String>> = value.withIndex()
        fun sequence(value: Sequence<Int>?): Sequence<IndexedValue<Int>>? = value?.withIndex()
        fun array(value: Array<out String>): Iterable<IndexedValue<String>> = value.withIndex()
        fun primitive(value: IntArray): Iterable<IndexedValue<Int>> = value.withIndex()
        fun iterator(value: Iterator<String>): Iterator<IndexedValue<String>> = value.withIndex()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("withIndex")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func missingAndInvalidWithIndexDeclarationsAreNotFabricated() throws {
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.withIndex()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "withIndex")])
        _ = try semaContext(from: """
        fun wrong(value: List<Int>) = value.withIndex(42)
        fun map(value: Map<Int, Int>) = value.withIndex()
        """, expecting: [.error(count: 2)], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

#if canImport(Testing)
@Suite
struct FoldOrdinaryResolutionTests {
    @Test
    func collectionFoldUsesDeclaredReceiverAndAccumulator() throws {
        let ctx = try semaContext(from: ["""
        class Fixed<U> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "xy").iterator()
        }
        fun nullable(items: List<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun set(items: Set<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun sequence(items: Sequence<Int>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + value }
        fun inherited(items: Fixed<Boolean>): Int? =
            items.fold(null) { acc, value -> (acc ?: 0) + (value?.length ?: 0) }
        fun named(items: List<Int>): Int =
            items.fold(operation = { acc, value -> acc + value }, initial = 10)
        fun lexical(items: List<Int>): Int {
            fun List<Int>.fold(seed: Int, op: (Int, Int) -> Int): Int = op(seed, 100)
            return items.fold(10) { acc, value -> acc + value }
        }
        fun nonLocal(items: List<Int>): Int {
            items.fold(10) { acc, value -> if (value == 2) return acc; acc + value }
            return -1
        }
        """], includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let paths = Set(ctx.options.inputs)
        let nullableInt = sema.types.makeNullable(sema.types.intType)
        var sourceBindings = 0
        var lexicalBindings = 0
        var nullableBindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "fold",
                  let range = ast.arena.exprRange(id),
                  paths.contains(ctx.sourceManager.path(of: range.start.file))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.externalLinkName(for: symbol.id) == nil)
            if symbol.flags.contains(.localFunction) {
                lexicalBindings += 1
            } else {
                #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                sourceBindings += 1
                if sema.bindings.exprType(for: id) == nullableInt {
                    nullableBindings += 1
                    #expect(binding.substitutedTypeArguments.last == nullableInt)
                }
            }
        }
        #expect(sourceBindings == 6)
        #expect(lexicalBindings == 1)
        #expect(nullableBindings == 4)
    }
}
#endif

@Suite
struct SequenceRunningFoldDeclarationTests {
    @Test
    func officialAndCompatibilityImportsUseDeclaredArgumentMapping() throws {
        let context = try kirContext(from: """
        import kotlin.sequences.scanIndexed as officialScanIndexed
        import kotlin.sequences.runningFold as officialRunningFold
        import kotlin.collections.scan as legacyScan
        import kotlin.collections.runningFoldIndexed as legacyRunningFoldIndexed

        fun calls(values: Sequence<Int>) {
            values.scan(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.officialScanIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
            values.officialRunningFold(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.runningFoldIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
            values.legacyScan(operation = { acc: Int, x: Int -> acc + x }, initial = 1)
            values.legacyRunningFoldIndexed(operation = { i: Int, acc: Int, x: Int -> i + acc + x }, initial = 1)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let expected = [
            "scan": ["kotlin", "sequences", "scan"],
            "officialScanIndexed": ["kotlin", "sequences", "scanIndexed"],
            "officialRunningFold": ["kotlin", "sequences", "runningFold"],
            "runningFoldIndexed": ["kotlin", "sequences", "runningFoldIndexed"],
            "legacyScan": ["kotlin", "collections", "scan"],
            "legacyRunningFoldIndexed": ["kotlin", "collections", "runningFoldIndexed"],
        ]
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return expected[context.interner.resolve(name)] != nil
        }
        #expect(calls.count == expected.count)
        for call in calls {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(call) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == expected[context.interner.resolve(name)])
            #expect(binding.parameterMapping == [0: 1, 1: 0])
        }
    }
}

@Suite
struct SequenceRunningReduceDeclarationTests {
    @Test
    func declaredSequenceReducersPreserveTheWiderAccumulator() throws {
        let context = try kirContext(from: """
        fun widened(values: Sequence<Int>): Sequence<Number> =
            values.runningReduce(operation = { acc: Number, value: Int -> acc.toDouble() + value })
        fun indexed(values: Sequence<Int>?, operation: (Int, Number, Int) -> Number): Sequence<Number>? =
            values?.runningReduceIndexed(operation = operation)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["runningReduce", "runningReduceIndexed"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        let sequence = try #require(context.symbol("kotlin.sequences.Sequence"))
        let number = try #require(context.symbol("kotlin.Number"))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName.dropLast().map(context.interner.resolve) == ["kotlin", "sequences"])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared Sequence receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == sequence)
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
            let accumulator = try #require(binding.substitutedTypeArguments.first)
            guard case let .classType(nominalAccumulator) = sema.types.kind(of: accumulator) else {
                Issue.record("Expected Number accumulator"); continue
            }
            #expect(nominalAccumulator.classSymbol == number)
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func officialAndLegacyImportsRetainTheirSeparateOwners() throws {
        let context = try kirContext(from: """
        import kotlin.sequences.runningReduce
        import kotlin.sequences.runningReduceIndexed
        import kotlin.sequences.runningReduce as officialReduce
        import kotlin.sequences.runningReduceIndexed as officialReduceIndexed
        import kotlin.collections.runningReduce as legacyReduce
        import kotlin.collections.runningReduceIndexed as legacyReduceIndexed

        fun reduce(values: Sequence<Int>) {
            values.runningReduce(operation = { acc: Int, x: Int -> acc + x })
            values.runningReduceIndexed(operation = { i: Int, acc: Int, x: Int -> acc + x + i })
            values.officialReduce(operation = { acc: Int, x: Int -> acc + x })
            values.officialReduceIndexed(operation = { i: Int, acc: Int, x: Int -> acc + x + i })
            values.legacyReduce(operation = { acc: Int, x: Int -> acc + x })
            values.legacyReduceIndexed(operation = { i: Int, acc: Int, x: Int -> acc + x + i })
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let expected = [
            "runningReduce": ["kotlin", "sequences", "runningReduce"],
            "runningReduceIndexed": ["kotlin", "sequences", "runningReduceIndexed"],
            "officialReduce": ["kotlin", "sequences", "runningReduce"],
            "officialReduceIndexed": ["kotlin", "sequences", "runningReduceIndexed"],
            "legacyReduce": ["kotlin", "collections", "runningReduce"],
            "legacyReduceIndexed": ["kotlin", "collections", "runningReduceIndexed"],
        ]
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return expected[context.interner.resolve(name)] != nil
        }
        #expect(calls.count == expected.count)
        for call in calls {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(call) else { continue }
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(context.interner.resolve) == expected[context.interner.resolve(name)])
        }
    }
}
