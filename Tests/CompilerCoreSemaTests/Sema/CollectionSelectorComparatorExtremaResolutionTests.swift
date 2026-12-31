@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionSelectorComparatorExtremaResolutionTests {
    @Test
    func requiresApplicableComparatorAndSelector() throws {
        let cases: [(call: String, code: String)] = [
            ("listOf(1,2).maxOfWith(1) { it }", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).minOfWith(1) { it }", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).maxOfWithOrNull(1) { it }", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).minOfWithOrNull(1) { it }", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).maxOfWith(1,2)", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).minOfWith()", "KSWIFTK-SEMA-0480"),
            ("setOf(1,2).maxOfWith(1) { it }", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).minOfWith(1) { it }", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).maxOfWithOrNull(1) { it }", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).minOfWithOrNull(1) { it }", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).maxOfWith(1,2)", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).minOfWith()", "KSWIFTK-SEMA-0480"),
        ]
        let source = cases.enumerated().map { index, row in
            "fun invalid\(index)() = \(row.call)"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source,
            expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            guard case .memberCall = ast.arena.expr(id),
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user else { return nil }
            return (id, range)
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        try #require(calls.count == cases.count)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == cases.count)
        for (row, call) in zip(cases, calls) {
            let (id, range) = call
            #expect(range.end.offset - range.start.offset == row.call.utf8.count)
            #expect(errors.filter { $0.primaryRange == range }.map(\.code) == [row.code])
            #expect(sema.bindings.callBinding(for: id) == nil)
        }
    }

    @Test(arguments: ["List", "Set"])
    func selectsSourceAndLexicalSelectorComparatorOverloads(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.maxOfWith(a: Int, selector: (Int)->Int): String = "own:" + (a+selector(1))
        fun \(receiver)<Int>.minOfWith(a: Int): String = "min:" + a
        fun maximum(comparator: Comparator<Int>): Int =
            \(factory)(1,3,2).maxOfWith(comparator) { it*2 }
        fun minimum(comparator: Comparator<Int>, selector: (Int)->Int): Int =
            \(factory)(1,3,2).minOfWith(comparator, selector)
        fun maximumOrNull(comparator: Comparator<Int>, selector: (Int)->Int): Int? =
            \(factory)(1,3,2).maxOfWithOrNull(comparator, selector)
        fun minimumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).minOfWithOrNull(comparator) { it*2 }
        fun ownMax(): String = \(factory)(1,2).maxOfWith(7) { it*2 }
        fun ownMin(): String = \(factory)(1,2).minOfWith(3)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxOfWith", "kotlin.collections.maxOfWithOrNull",
            "kotlin.collections.minOfWith", "kotlin.collections.minOfWithOrNull",
            "probe.maxOfWith", "probe.minOfWith",
        ])
    }

    @Test
    func collectionMinimumExtremaUnusualArityUsesDeclaredApplicability() throws {
        let ctx = try semaContext(from: """
        package probe
        fun Collection<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Collection<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun Collection<Int>.minOfWith(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun Collection<Int>.minOfWithOrNull(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun own(values: Collection<Int>) {
            val a: String = values.minWith(1) { it.toString() }
            val b: String = values.minWithOrNull(2) { it.toString() }
            val c: String = values.minOfWith(3, 4) { it.toString() }
            val d: String = values.minOfWithOrNull(5, 6) { it.toString() }
        }
        fun intComparator(c: Comparator<Int>): Comparator<Int> = c
        fun textComparator(c: Comparator<String>): Comparator<String> = c
        fun doubleComparator(c: Comparator<Double>): Comparator<Double> = c
        fun Collection<Int>.minWith(c: Comparator<String>): String = "own"
        fun Collection<Int>.minWithOrNull(c: Comparator<String>): String = "own?"
        fun Collection<Int>.minOfWith(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun Collection<Int>.minOfWithOrNull(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun standard(standardValues: Collection<Int>, comparator: Comparator<Int>, selector: (Int) -> Int) {
            val a: Int = standardValues.minWith(intComparator(comparator))
            val b: Int? = standardValues.minWithOrNull(intComparator(comparator))
            val c: Int = standardValues.minOfWith(intComparator(comparator), selector)
            val d: Int? = standardValues.minOfWithOrNull(intComparator(comparator), selector)
        }
        fun typed(typedValues: Collection<Int>, comparator: Comparator<String>, selector: (Int) -> String) {
            val a: String = typedValues.minWith(textComparator(comparator))
            val b: String = typedValues.minWithOrNull(textComparator(comparator))
            val c: String = typedValues.minOfWith(textComparator(comparator), selector)
            val d: String = typedValues.minOfWithOrNull(textComparator(comparator), selector)
        }
        fun MutableSet<Int>.maxWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableSet<Int>.maxWith(c: Comparator<String>): String = "own"
        fun MutableSet<Int>.maxWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableSet<Int>.maxWithOrNull(c: Comparator<String>): String = "own"
        fun MutableSet<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableSet<Int>.minWith(c: Comparator<String>): String = "own"
        fun MutableSet<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableSet<Int>.minWithOrNull(c: Comparator<String>): String = "own"
        fun ownMutable(mutableValues: MutableSet<Int>) {
            val v0: String = mutableValues.maxWith(1) { it.toString() }
            val v1: String = mutableValues.maxWithOrNull(2) { it.toString() }
            val v2: String = mutableValues.minWith(3) { it.toString() }
            val v3: String = mutableValues.minWithOrNull(4) { it.toString() }
        }
        fun standardMutable(standardMutableValues: MutableSet<Int>, comparator: Comparator<Int>) {
            val v0: Int = standardMutableValues.maxWith(intComparator(comparator))
            val v1: Int? = standardMutableValues.maxWithOrNull(intComparator(comparator))
            val v2: Int = standardMutableValues.minWith(intComparator(comparator))
            val v3: Int? = standardMutableValues.minWithOrNull(intComparator(comparator))
        }
        fun typedMutable(typedMutableValues: MutableSet<Int>, comparator: Comparator<String>) {
            val v0: String = typedMutableValues.maxWith(textComparator(comparator))
            val v1: String = typedMutableValues.maxWithOrNull(textComparator(comparator))
            val v2: String = typedMutableValues.minWith(textComparator(comparator))
            val v3: String = typedMutableValues.minWithOrNull(textComparator(comparator))
        }
        fun contextualMutable(lexicalContextualMutableValues: MutableSet<Int>) {
            val v0: String = lexicalContextualMutableValues.maxWith { a, b -> a.length - b.length }
            val v1: String = lexicalContextualMutableValues.maxWithOrNull { a, b -> a.length - b.length }
            val v2: String = lexicalContextualMutableValues.minWith { a, b -> a.length - b.length }
            val v3: String = lexicalContextualMutableValues.minWithOrNull { a, b -> a.length - b.length }
        }
        fun contextualMutableTyped(typedContextualMutableValues: MutableSet<Int>) {
            val v0: Int = typedContextualMutableValues.maxWith(Comparator<Int> { a, b -> a - b })
            val v1: Int? = typedContextualMutableValues.maxWithOrNull(Comparator<Int> { a, b -> a - b })
            val v2: Int = typedContextualMutableValues.minWith(Comparator<Int> { a, b -> a - b })
            val v3: Int? = typedContextualMutableValues.minWithOrNull(Comparator<Int> { a, b -> a - b })
        }
        fun badMutableTypes(badMutableValues: MutableSet<Int>, comparator: Comparator<Double>) {
            badMutableValues.maxWith(doubleComparator(comparator))
            badMutableValues.maxWithOrNull(doubleComparator(comparator))
            badMutableValues.minWith(doubleComparator(comparator))
            badMutableValues.minWithOrNull(doubleComparator(comparator))
        }
        fun badMutableArity(badMutableValues: MutableSet<Int>) {
            badMutableValues.maxWith()
            badMutableValues.maxWithOrNull(1, 2, 3)
            badMutableValues.minWith()
            badMutableValues.minWithOrNull(1, 2, 3)
        }
        fun ownerControls(standardListValues: List<Int>, standardSetValues: Set<Int>, standardCollectionValues: Collection<Int>, comparator: Comparator<Int>) {
            val a: Int = standardListValues.maxWith(intComparator(comparator))
            val b: Int = standardSetValues.maxWith(intComparator(comparator))
            val c: Int = standardCollectionValues.maxWith(intComparator(comparator))
        }
        fun MutableSet<Int>.maxOfWith(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableSet<Int>.maxOfWith(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun MutableSet<Int>.maxOfWithOrNull(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableSet<Int>.maxOfWithOrNull(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun MutableSet<Int>.minOfWith(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableSet<Int>.minOfWith(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun MutableSet<Int>.minOfWithOrNull(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableSet<Int>.minOfWithOrNull(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun ownMutableSelectors(mutableValues: MutableSet<Int>) {
            val v0: String = mutableValues.maxOfWith(1, 2) { it.toString() }
            val v1: String = mutableValues.maxOfWithOrNull(2, 2) { it.toString() }
            val v2: String = mutableValues.minOfWith(3, 2) { it.toString() }
            val v3: String = mutableValues.minOfWithOrNull(4, 2) { it.toString() }
        }
        fun standardMutableSelectors(standardMutableValues: MutableSet<Int>, comparator: Comparator<Int>, selector: (Int) -> Int) {
            val v0: Int = standardMutableValues.maxOfWith(intComparator(comparator), selector)
            val v1: Int? = standardMutableValues.maxOfWithOrNull(intComparator(comparator), selector)
            val v2: Int = standardMutableValues.minOfWith(intComparator(comparator), selector)
            val v3: Int? = standardMutableValues.minOfWithOrNull(intComparator(comparator), selector)
        }
        fun typedMutableSelectors(typedMutableValues: MutableSet<Int>, comparator: Comparator<String>, selector: (Int) -> String) {
            val v0: String = typedMutableValues.maxOfWith(textComparator(comparator), selector)
            val v1: String = typedMutableValues.maxOfWithOrNull(textComparator(comparator), selector)
            val v2: String = typedMutableValues.minOfWith(textComparator(comparator), selector)
            val v3: String = typedMutableValues.minOfWithOrNull(textComparator(comparator), selector)
        }
        fun contextualMutableSelectors(contextualMutableValues: MutableSet<Int>, selector: (Int) -> Int) {
            val v0: Int = contextualMutableValues.maxOfWith({ a: Int, b: Int -> a - b }, selector)
            val v1: Int? = contextualMutableValues.maxOfWithOrNull({ a: Int, b: Int -> a - b }, selector)
            val v2: Int = contextualMutableValues.minOfWith({ a: Int, b: Int -> a - b }, selector)
            val v3: Int? = contextualMutableValues.minOfWithOrNull({ a: Int, b: Int -> a - b }, selector)
        }
        fun badMutableSelectorTypes(badMutableValues: MutableSet<Int>, comparator: Comparator<Double>, selector: (Int) -> String) {
            badMutableValues.maxOfWith(doubleComparator(comparator), selector)
            badMutableValues.maxOfWithOrNull(doubleComparator(comparator), selector)
            badMutableValues.minOfWith(doubleComparator(comparator), selector)
            badMutableValues.minOfWithOrNull(doubleComparator(comparator), selector)
        }
        fun badMutableSelectorArity(badMutableValues: MutableSet<Int>) {
            badMutableValues.maxOfWith()
            badMutableValues.maxOfWithOrNull(1, 2, 3, 4)
            badMutableValues.minOfWith()
            badMutableValues.minOfWithOrNull(1, 2, 3, 4)
        }
        fun selectorOwnerControl(standardCollectionValues: Collection<Int>, comparator: Comparator<Int>, selector: (Int) -> Int): Int =
            standardCollectionValues.maxOfWith(intComparator(comparator), selector)
        fun MutableCollection<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableCollection<Int>.minWith(c: Comparator<String>): String = "own"
        fun MutableCollection<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun MutableCollection<Int>.minWithOrNull(c: Comparator<String>): String = "own"
        fun MutableCollection<Int>.minOfWith(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableCollection<Int>.minOfWith(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun MutableCollection<Int>.minOfWithOrNull(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun MutableCollection<Int>.minOfWithOrNull(c: Comparator<String>, selector: (Int) -> String): String = selector(0)
        fun ownMutableCollection(mutableCollectionValues: MutableCollection<Int>) {
            val v0: String = mutableCollectionValues.minWith(1) { it.toString() }
            val v1: String = mutableCollectionValues.minWithOrNull(2) { it.toString() }
            val v2: String = mutableCollectionValues.minOfWith(3, 2) { it.toString() }
            val v3: String = mutableCollectionValues.minOfWithOrNull(4, 2) { it.toString() }
        }
        fun standardMutableCollection(standardMutableCollectionValues: MutableCollection<Int>, comparator: Comparator<Int>, selector: (Int) -> Int) {
            val v0: Int = standardMutableCollectionValues.minWith(intComparator(comparator))
            val v1: Int? = standardMutableCollectionValues.minWithOrNull(intComparator(comparator))
            val v2: Int = standardMutableCollectionValues.minOfWith(intComparator(comparator), selector)
            val v3: Int? = standardMutableCollectionValues.minOfWithOrNull(intComparator(comparator), selector)
            val max: Int = standardMutableCollectionValues.maxWith(intComparator(comparator))
            val maxSelector: Int = standardMutableCollectionValues.maxOfWith(intComparator(comparator), selector)
        }
        fun typedMutableCollection(typedMutableCollectionValues: MutableCollection<Int>, comparator: Comparator<String>, selector: (Int) -> String) {
            val v0: String = typedMutableCollectionValues.minWith(textComparator(comparator))
            val v1: String = typedMutableCollectionValues.minWithOrNull(textComparator(comparator))
            val v2: String = typedMutableCollectionValues.minOfWith(textComparator(comparator), selector)
            val v3: String = typedMutableCollectionValues.minOfWithOrNull(textComparator(comparator), selector)
        }
        fun contextualMutableCollection(contextualMutableValues: MutableCollection<Int>, selector: (Int) -> Int) {
            val v2: Int = contextualMutableValues.minOfWith({ a: Int, b: Int -> a - b }, selector)
            val v3: Int? = contextualMutableValues.minOfWithOrNull({ a: Int, b: Int -> a - b }, selector)
        }
        fun contextualMutableCollectionLexical(lexicalContextualMutableValues: MutableCollection<Int>) {
            val v0: String = lexicalContextualMutableValues.minWith { a, b -> a.length - b.length }
            val v1: String = lexicalContextualMutableValues.minWithOrNull { a, b -> a.length - b.length }
        }
        fun contextualMutableCollectionTyped(typedContextualMutableValues: MutableCollection<Int>) {
            val v0: Int = typedContextualMutableValues.minWith(Comparator<Int> { a, b -> a - b })
            val v1: Int? = typedContextualMutableValues.minWithOrNull(Comparator<Int> { a, b -> a - b })
        }
        fun badMutableCollectionTypes(badMutableValues: MutableCollection<Int>, comparator: Comparator<Double>, selector: (Int) -> String) {
            badMutableValues.minWith(doubleComparator(comparator))
            badMutableValues.minWithOrNull(doubleComparator(comparator))
            badMutableValues.minOfWith(doubleComparator(comparator), selector)
            badMutableValues.minOfWithOrNull(doubleComparator(comparator), selector)
        }
        fun badMutableCollectionArity(badMutableValues: MutableCollection<Int>) {
            badMutableValues.minWith()
            badMutableValues.minWithOrNull(1, 2, 3)
            badMutableValues.minOfWith()
            badMutableValues.minOfWithOrNull(1, 2, 3, 4)
        }
        fun badTypes(badValues: Collection<Int>, comparator: Comparator<Double>, selector: (Int) -> String) {
            badValues.minWith(doubleComparator(comparator))
            badValues.minWithOrNull(doubleComparator(comparator))
            badValues.minOfWith(doubleComparator(comparator), selector)
            badValues.minOfWithOrNull(doubleComparator(comparator), selector)
        }
        fun bad(badValues: Collection<Int>) {
            badValues.minWith()
            badValues.minWithOrNull(1, 2, 3)
            badValues.minOfWith()
            badValues.minOfWithOrNull(1, 2, 3, 4)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        var contextualMutableCalls = 0
        var lexicalContextualMutableCalls = 0
        var typedContextualMutableCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "maxWithOrNull", "minWith", "minWithOrNull", "maxOfWith", "maxOfWithOrNull",
                   "minOfWith", "minOfWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["badValues", "badMutableValues"].contains(ctx.interner.resolve(receiverName)) {
                invalidRanges.append(range)
                let expectedCode: String
                switch arguments.count {
                case 0: expectedCode = "KSWIFTK-SEMA-0480" // Missing required parameter.
                case 1: expectedCode = "KSWIFTK-SEMA-0473" // Incompatible Comparator.
                case 2: expectedCode = "KSWIFTK-TYPE-0001" // Incompatible selector/comparator bounds.
                case 3, 4: expectedCode = "KSWIFTK-SEMA-0002" // Extra arguments.
                default:
                    Issue.record("Unexpected invalid-call shape at \(range)")
                    continue
                }
                #expect(ctx.errorDiagnostics.filter { $0.primaryRange == range }.map(\.code) == [expectedCode])
                #expect(sema.bindings.callBinding(for: id) == nil)
                continue
            }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["lexicalContextualMutableValues", "typedContextualMutableValues"].contains(ctx.interner.resolve(receiverName)) {
                let lexical = ctx.interner.resolve(receiverName) == "lexicalContextualMutableValues"
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let expectedPackage = lexical ? ["probe"] : ["kotlin", "collections"]
                #expect(symbol.fqName.map(ctx.interner.resolve) == expectedPackage + [ctx.interner.resolve(name)])
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                if lexical {
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    #expect(signature.receiverType == sema.bindings.exprType(for: receiver))
                    lexicalContextualMutableCalls += 1
                } else {
                    let expected = ctx.interner.resolve(name).hasSuffix("OrNull")
                        ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
                    #expect(sema.bindings.exprType(for: id) == expected)
                    typedContextualMutableCalls += 1
                }
                continue
            }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "contextualMutableValues" {
                let returnType = ctx.interner.resolve(name).hasSuffix("OrNull")
                    ? sema.types.makeNullable(sema.types.intType)
                    : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == returnType)
                contextualMutableCalls += 1
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: arguments.indices.map { ($0, $0) }))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["standardValues", "standardMutableValues", "standardListValues",
                "standardSetValues", "standardCollectionValues", "standardMutableCollectionValues"].contains(ctx.interner.resolve(receiverName)) {
                let returnType = ctx.interner.resolve(name).hasSuffix("OrNull")
                    ? sema.types.makeNullable(sema.types.intType)
                    : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == returnType)
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            } else {
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
                   ["mutableValues", "typedMutableValues", "mutableCollectionValues",
                    "typedMutableCollectionValues"].contains(ctx.interner.resolve(receiverName)) {
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                        Issue.record("Expected a nominal extension receiver")
                        continue
                    }
                    let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                    let ownerName = ["mutableValues", "typedMutableValues"].contains(ctx.interner.resolve(receiverName))
                        ? "MutableSet" : "MutableCollection"
                    #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ownerName])
                }
            }
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxOfWith", "kotlin.collections.maxOfWith",
            "kotlin.collections.maxOfWith", "kotlin.collections.maxOfWithOrNull",
            "kotlin.collections.maxWith", "kotlin.collections.maxWith",
            "kotlin.collections.maxWith", "kotlin.collections.maxWith",
            "kotlin.collections.maxWith", "kotlin.collections.maxWithOrNull",
            "kotlin.collections.minOfWith", "kotlin.collections.minOfWith",
            "kotlin.collections.minOfWith", "kotlin.collections.minOfWithOrNull",
            "kotlin.collections.minOfWithOrNull", "kotlin.collections.minOfWithOrNull",
            "kotlin.collections.minWith", "kotlin.collections.minWith",
            "kotlin.collections.minWith", "kotlin.collections.minWithOrNull",
            "kotlin.collections.minWithOrNull", "kotlin.collections.minWithOrNull",
            "probe.maxOfWith", "probe.maxOfWith",
            "probe.maxOfWithOrNull", "probe.maxOfWithOrNull",
            "probe.maxWith", "probe.maxWith",
            "probe.maxWithOrNull", "probe.maxWithOrNull",
            "probe.minOfWith", "probe.minOfWith",
            "probe.minOfWith", "probe.minOfWith",
            "probe.minOfWith", "probe.minOfWith",
            "probe.minOfWithOrNull", "probe.minOfWithOrNull",
            "probe.minOfWithOrNull", "probe.minOfWithOrNull",
            "probe.minOfWithOrNull", "probe.minOfWithOrNull",
            "probe.minWith", "probe.minWith",
            "probe.minWith", "probe.minWith",
            "probe.minWith", "probe.minWith",
            "probe.minWithOrNull", "probe.minWithOrNull",
            "probe.minWithOrNull", "probe.minWithOrNull",
            "probe.minWithOrNull", "probe.minWithOrNull",
        ])
        #expect(contextualMutableCalls == 6)
        #expect(lexicalContextualMutableCalls == 6)
        #expect(typedContextualMutableCalls == 6)
        #expect(invalidRanges.count == 32)
        #expect(ctx.errorDiagnostics.count == invalidRanges.count)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }

}
