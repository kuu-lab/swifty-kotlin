@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionCallbackArgumentShapeTests {
    @Test
    func localAggregateExtensionsOwnTypedAndContextualCallbacks() throws {
        let receivers = ["List", "MutableList", "Set", "MutableSet",
                         "Collection", "MutableCollection", "Iterable", "Sequence"]
        let probes = receivers.map { receiver in
            """
            fun probe\(receiver)(r: \(receiver)<Int>, p: (Int) -> Boolean, f: (Int) -> Int) {
                fun \(receiver)<Int>.count(predicate: (Int) -> Boolean): String = "own"
                fun \(receiver)<Int>.sumOf(selector: (Int) -> Int): String = "own"
                val a = r.count(p)
                val b = r.count { it > 0 }
                val c = r.sumOf(f)
                val d = r.sumOf { it }
                val factoryCount: String = r.count(aggregatePredicate())
                val factorySum: String = r.sumOf(aggregateSelector())
                val genericCount: String = r.count(aggregateFactory(true))
                val genericSum: String = r.sumOf(aggregateFactory(3))
            }
            """
        }.joined(separator: "\n")
        let ordinarySource = """

        fun ordinary(values: List<Int>, p: (Int) -> Boolean, f: (Int) -> Int) {
            fun List<Int>.count(word: String): String = word
            fun List<Int>.sumOf(word: String): String = word
            val a: Int = values.count(p)
            val b: Int = values.count { it > 0 }
            val c: Int = values.sumOf(f)
            val d: Int = values.sumOf { it }
        }
        """
        let factorySource = """

        fun aggregatePredicate(): (Int) -> Boolean = { it > 0 }
        fun aggregateSelector(): (Int) -> Int = { it }
        fun <T> aggregateFactory(value: T): (Int) -> T = { value }
        fun nullableFactory(r: List<Int>?) {
            fun List<Int>.count(p: (Int) -> Boolean): String = "own"
            fun List<Int>.sumOf(p: (Int) -> Int): String = "own"
            val a: String? = r?.count(aggregatePredicate())
            val b: String? = r?.sumOf(aggregateSelector())
        }
        """
        let ctx = try semaContext(from: probes + ordinarySource + factorySource, includeStdlib: true)
        // An inapplicable scalar-only lexical function also cannot suppress
        // the existing no-stdlib aggregate compatibility path.
        _ = try semaContext(from: ordinarySource + """

        fun wrongCallbackType(values: List<Int>, p: (Int) -> Boolean, f: (Int) -> Int) {
            fun List<Int>.count(p: (String) -> Boolean): String = "own"
            fun List<Int>.sumOf(p: (String) -> Int): String = "own"
            val a: Int = values.count(p)
            val b: Int = values.sumOf(f)
        }
        fun wrongCallbackArity(values: List<Int>) {
            fun List<Int>.count(p: (Int, Int) -> Boolean): String = "own"
            fun List<Int>.sumOf(p: (Int, Int) -> Int): String = "own"
            val a: Int = values.count { it > 0 }
            val b: Int = values.sumOf { it }
        }
        fun wrongAnnotatedCallback(values: List<Int>) {
            fun List<Int>.count(p: (String) -> Boolean): String = "own"
            fun List<Int>.sumOf(p: (String) -> Int): String = "own"
            val a: Int = values.count { x: Int -> x > 0 }
            val b: Int = values.sumOf { x: Int -> x }
        }
        fun aggregatePredicate(): (Int) -> Boolean = { it > 0 }
        fun aggregateSelector(): (Int) -> Int = { it }
        fun wrongCallbackFactory(values: List<Int>) {
            fun List<Int>.count(p: (String) -> Boolean): String = "own"
            fun List<Int>.sumOf(p: (String) -> Int): String = "own"
            val a: Int = values.count(aggregatePredicate())
            val b: Int = values.sumOf(aggregateSelector())
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let user = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let names = ["count", "sumOf"]
        let calls = names.flatMap {
            memberCallExprIDs(named: $0, in: ast, interner: ctx.interner)
        }.filter { isUserSourceExpr($0, in: ctx) }
        var lexicalCalls = 0
        var ordinaryCalls = 0
        for id in calls {
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(receiver)
            else { continue }
            if ctx.interner.resolve(name) == "r" {
                lexicalCalls += 1
                let binding = try #require(sema.bindings.callBinding(for: id))
                #expect(binding.parameterMapping == [0: 0])
                let target = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(target.declSite?.start.file == user)
                #expect(target.flags.contains(.localFunction))
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            } else if ctx.interner.resolve(name) == "values" {
                ordinaryCalls += 1
                if let binding = sema.bindings.callBinding(for: id) {
                    #expect(sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file != user)
                }
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            }
        }
        #expect(lexicalCalls == 64)
        #expect(ordinaryCalls == 4)
    }

    @Test(arguments: [
        "listOf(1,2).count(1)", "listOf(1,2).count(1,2)",
        "listOf(1,2).forEach(1)", "listOf(1,2).forEach()",
        "listOf(1,2).forEach(1,2)",
        "setOf(1,2).count(1)", "setOf(1,2).count(1,2)",
        "setOf(1,2).forEach(1)", "setOf(1,2).forEach()",
        "setOf(1,2).forEach(1,2)",
    ])
    func rejectsInvalidCallbackShapes(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func resolvesLexicalOverloadAndFunctionValues(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.count(a: Int, b: Int): String = "count:" + (a+b)
        fun \(receiver)<Int>.forEach(a: Int): String = "each:" + a
        fun ownCount(): String = \(factory)(1,2).count(1,2)
        fun ownEach(): String = \(factory)(1,2).forEach(3)
        fun makePredicate(): (Int)->Boolean = { it > 1 }
        fun functionValues(p: (Int)->Boolean, a: (Int)->Unit): Int {
            \(factory)(1,2).forEach(a)
            return \(factory)(1,2).count(p) + \(factory)(1,2).count(makePredicate())
        }
        fun contextual(): Int {
            \(factory)(1,2).forEach { println(it) }
            return \(factory)(1,2).count { it > 1 }
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["count", "forEach"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.count", "kotlin.collections.count", "kotlin.collections.count",
            "kotlin.collections.forEach", "kotlin.collections.forEach",
            "probe.count", "probe.forEach",
        ])
    }

    @Test(arguments: [
        "fun invalid(xs:Sequence<Int>, f:(String)->Unit) = xs.forEach(f)",
        "fun invalid(xs:Sequence<Int>, f:(Int,Int)->Unit) = xs.forEach(f)",
        "fun invalid(xs:Sequence<Int>) = xs.forEach(1)",
        "fun invalid(xs:Sequence<Int>) = xs.forEach()",
        "fun invalid(xs:Sequence<Int>) = xs.forEach(1,2)",
    ])
    func sequenceForEachRequiresApplicableSourceCallback(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func sequenceForEachPreservesCanonicalAndLexicalCalls() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Sequence<Int>.forEach(f:(String)->Unit):String { f("abc"); return "own" }
            fun Sequence<Int>.forEach(x:Int):String = "scalar:" + x
            fun a(xs:Sequence<Int>, f:(Int)->Unit):Unit = xs.forEach(f)
            fun b(xs:Sequence<Int>, f:(String)->Unit):String = xs.forEach(f)
            fun c(xs:Sequence<Int>):String = xs.forEach(1)
            fun Collection<Int>.count(marker: Int, action: (Int) -> String): String = action(marker)
            fun Collection<Int>.forEach(marker: Int, action: (Int) -> String): String = action(marker)
            fun ownCount(values: Collection<Int>): String = values.count(1) { it.toString() }
            fun ownEach(values: Collection<Int>): String = values.forEach(1) { it.toString() }
            fun keepCount(values: Collection<Int>): Int = values.count()
            fun Collection<Int>.forEach(action: (String) -> Unit): String { action("text"); return "own" }
            fun Collection<Int>.forEach(marker: Int): String = marker.toString()
            fun standardCollection(standardValues: Collection<Int>, action: (Int) -> Unit): Unit = standardValues.forEach(action)
            fun ownTyped(typedValues: Collection<Int>, action: (String) -> Unit): String = typedValues.forEach(action)
            fun ownScalar(scalarValues: Collection<Int>): String = scalarValues.forEach(7)
            fun badFunction(badValues: Collection<Int>, action: (Int, Int) -> Unit) = badValues.forEach(action)
            fun badScalar(badValues: Collection<Int>) = badValues.forEach(true)
            fun MutableSet<Int>.count(marker: Int): String = marker.toString()
            fun standardSet(standardSetValues: MutableSet<Int>, predicate: (Int) -> Boolean, action: (Int) -> Unit): Int {
                standardSetValues.forEach(action)
                return standardSetValues.count(predicate)
            }
            fun zeroSet(zeroSetValues: MutableSet<Int>): Int = zeroSetValues.count()
            fun contextualSet(contextualSetValues: MutableSet<Int>): Int {
                contextualSetValues.forEach { println(it) }
                return contextualSetValues.count { it > 0 }
            }
            fun lexicalSetCount(lexicalSetValues: MutableSet<Int>): String = lexicalSetValues.count(1) { it.toString() }
            fun lexicalSetEach(lexicalSetValues: MutableSet<Int>): String = lexicalSetValues.forEach(1) { it.toString() }
            fun lexicalSetScalar(lexicalSetValues: MutableSet<Int>): String = lexicalSetValues.count(7)
            fun lexicalSetTyped(lexicalSetValues: MutableSet<Int>, action: (String) -> Unit): String = lexicalSetValues.forEach(action)
            fun badSet(badSetValues: MutableSet<Int>, predicate: (Int) -> String, action: (Int, Int) -> Unit) {
                badSetValues.count(predicate)
                badSetValues.forEach(action)
                badSetValues.count(1, 2, 3)
                badSetValues.forEach()
            }
            fun MutableCollection<Int>.forEach(marker: Int, action: (Int) -> String): String = action(marker)
            fun MutableCollection<Int>.forEach(action: (String) -> Unit): String { action("text"); return "own" }
            fun MutableCollection<Int>.forEach(marker: Int): String = marker.toString()
            fun standardMutableCollection(standardMutableValues: MutableCollection<Int>, action: (Int) -> Unit): Unit =
                standardMutableValues.forEach(action)
            fun lexicalMutableEach(lexicalMutableValues: MutableCollection<Int>): String = lexicalMutableValues.forEach(1) { it.toString() }
            fun lexicalMutableTyped(lexicalMutableValues: MutableCollection<Int>, action: (String) -> Unit): String = lexicalMutableValues.forEach(action)
            fun lexicalMutableScalar(lexicalMutableValues: MutableCollection<Int>): String = lexicalMutableValues.forEach(7)
            fun consume(value: Int) { println(value) }
            fun contextualMutable(contextualMutableValues: MutableCollection<Int>) {
                contextualMutableValues.forEach { value: Int -> println(value) }
                contextualMutableValues.forEach(::consume)
            }
            fun zeroMutableCount(contextualMutableValues: MutableCollection<Int>): Int = contextualMutableValues.count()
            fun badMutableCollection(badMutableValues: MutableCollection<Int>, action: (Int, Int) -> Unit) {
                badMutableValues.forEach(action)
                badMutableValues.forEach(true)
                badMutableValues.forEach()
                badMutableValues.forEach(1, 2, 3)
            }
            fun bad(badValues: Collection<Int>) {
                badValues.count(1, 2, 3)
                badValues.forEach()
                badValues.forEach(1, 2, 3)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(receiver, name, _, _, _) = expression,
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver) else { return false }
            return ctx.interner.resolve(name) == "forEach" && ctx.interner.resolve(receiverName) == "xs"
        }
        var targets: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == ["kotlin.sequences.forEach", "probe.forEach", "probe.forEach"])
        var lexicalTargets: [String] = []
        var invalidRanges: [SourceRange] = []
        var zeroArgumentCountCalls = 0
        var singleArgumentTargets: [String] = []
        var setSourceTargets: [String] = []
        var setLexicalTargets: [String] = []
        var setPreservedCalls = 0
        var mutableSourceTargets: [String] = []
        var mutableLexicalTargets: [String] = []
        var mutablePreservedCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["count", "forEach"].contains(ctx.interner.resolve(name)),
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            switch ctx.interner.resolve(receiverName) {
            case "badValues", "badSetValues", "badMutableValues":
                invalidRanges.append(range)
                let expectedCode: String
                switch arguments.count {
                case 0: expectedCode = "KSWIFTK-SEMA-0480"
                case 1: expectedCode = "KSWIFTK-SEMA-0473"
                case 3: expectedCode = "KSWIFTK-SEMA-0002"
                default:
                    Issue.record("Unexpected invalid callback argument count")
                    continue
                }
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(ctx.errorDiagnostics.filter { $0.primaryRange == range }.map(\.code) == [expectedCode])
            case "standardMutableValues", "lexicalMutableValues":
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let target = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: arguments.indices.map { ($0, $0) }))
                if ctx.interner.resolve(receiverName) == "standardMutableValues" {
                    mutableSourceTargets.append(target)
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(sema.bindings.exprType(for: id) == sema.types.unitType)
                } else {
                    mutableLexicalTargets.append(target)
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                        Issue.record("Expected nominal extension receiver")
                        continue
                    }
                    let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                    #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "MutableCollection"])
                }
            case "contextualMutableValues":
                let expected = ctx.interner.resolve(name) == "count" ? sema.types.intType : sema.types.unitType
                #expect(sema.bindings.exprType(for: id) == expected)
                mutablePreservedCalls += 1
            case "standardSetValues", "lexicalSetValues":
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let target = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: arguments.indices.map { ($0, $0) }))
                if ctx.interner.resolve(receiverName) == "standardSetValues" {
                    setSourceTargets.append(target)
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    let expected = ctx.interner.resolve(name) == "count" ? sema.types.intType : sema.types.unitType
                    #expect(sema.bindings.exprType(for: id) == expected)
                } else {
                    setLexicalTargets.append(target)
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                }
            case "zeroSetValues", "contextualSetValues":
                let expected = ctx.interner.resolve(name) == "count" ? sema.types.intType : sema.types.unitType
                #expect(sema.bindings.exprType(for: id) == expected)
                setPreservedCalls += 1
            case "standardValues", "typedValues", "scalarValues":
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                singleArgumentTargets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
                #expect(binding.parameterMapping == [0: 0])
                let expected = ctx.interner.resolve(receiverName) == "standardValues" ? sema.types.unitType : sema.types.stringType
                #expect(sema.bindings.exprType(for: id) == expected)
            case "values":
                if arguments.isEmpty {
                    #expect(ctx.interner.resolve(name) == "count")
                    #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                    zeroArgumentCountCalls += 1
                    continue
                }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                lexicalTargets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            default:
                break
            }
        }
        #expect(lexicalTargets.sorted() == ["probe.count", "probe.forEach"])
        #expect(zeroArgumentCountCalls == 1)
        #expect(singleArgumentTargets.sorted() == ["kotlin.collections.forEach", "probe.forEach", "probe.forEach"])
        #expect(setSourceTargets.sorted() == ["kotlin.collections.count", "kotlin.collections.forEach"])
        #expect(setLexicalTargets.sorted() == ["probe.count", "probe.count", "probe.forEach", "probe.forEach"])
        #expect(setPreservedCalls == 3)
        #expect(mutableSourceTargets == ["kotlin.collections.forEach"])
        #expect(mutableLexicalTargets.sorted() == ["probe.forEach", "probe.forEach", "probe.forEach"])
        #expect(mutablePreservedCalls == 3)
        #expect(invalidRanges.count == 13)
        #expect(ctx.errorDiagnostics.count == invalidRanges.count)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains {
                $0.start.file == range.start.file
                    && $0.start.offset <= range.start.offset
                    && range.start.offset < $0.end.offset
            }
        })
    }
}
