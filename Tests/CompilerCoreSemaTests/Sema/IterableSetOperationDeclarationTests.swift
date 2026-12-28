@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IterableSetOperationDeclarationTests {
    @Test
    func resolvesExplicitSetOperationsWithoutStdlib() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Set<out T> : Collection<T>
            fun <T> List<T>.union(other: Set<T>): Set<T> = other
            fun <T> Set<T>.intersect(other: List<T>): Set<T> = this
            fun <T> Set<T>.subtract(other: List<T>): Set<T> = this
            """,
            """
            fun check(list: List<Int>, set: Set<Int>) {
                list.union(other = set)
                set.intersect(other = list)
                set.subtract(other = list)
            }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["union", "intersect", "subtract"] {
            #expect(sema.bindings.callBindings.values.contains { binding in
                guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
                return symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name]
                    && binding.parameterMapping == [0: 0]
            })
        }
    }

    @Test
    func rejectsWrongLabelsAndNonIterableArgumentsThroughTheDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
            fun check(list: List<Int>, set: Set<Int>) {
                list.union(elements = set)
                set.intersect(other = 7)
                set.subtract(elements = list)
            }
            """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.count == 3)
    }

    @Test
    func preservesWideningNamedArgumentsAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
            fun List<Int>.union(other: String): String = other
            fun check(list: List<Int>, set: Set<Number?>, optional: Set<Number?>?) {
                val joined: Set<Number?> = list.union(other = set)
                val common: Set<Number?> = list intersect set
                val remainder: Set<Number?>? = optional?.subtract(other = list)
                val lexical: String = list.union(other = "local")
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        for name in ["union", "intersect", "subtract"] {
            #expect(sema.bindings.callBindings.values.contains { binding in
                guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
                return symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name]
                    && binding.parameterMapping == [0: 0]
            })
        }
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["union"]
        })
    }

    @Test(arguments: [
        "fun invalid(xs: Set<String>) = xs.sum()",
        "fun invalid(xs: Set<Boolean>) = xs.sum()",
        "fun invalid(xs: Set<Int?>) = xs.sum()",
        "fun invalid(xs: Set<Int>) = xs.sum(1)",
        "fun invalid(xs: Set<Int>) = xs.average(1)",
    ])
    func setNumericAggregatesRejectInapplicableCalls(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func setNumericAggregatesPreserveDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Set<String>.sum(): String = "words"
            fun Set<Int>.sum(n: Int): String = "sum:" + n
            fun Set<Int>.average(n: Int): String = "avg:" + n
            fun wordSum(): String = setOf("x").sum()
            fun ownSum(): String = setOf(1).sum(3)
            fun ownAverage(): String = setOf(1).average(5)
            fun standardSum(): Int = setOf(1, 2).sum()
            fun standardAverage(): Double = setOf(1.0, 2.0).average()
            fun Collection<Int>.sum(marker: Int, action: (Int) -> String): String = action(marker)
            fun Collection<Int>.average(marker: Int, action: (Int) -> String): String = action(marker)
            fun ownCollectionSum(values: Collection<Int>): String = values.sum(1) { it.toString() }
            fun ownCollectionAverage(values: Collection<Int>): String = values.average(2) { it.toString() }
            fun standardCollectionSum(values: Collection<Int>): Int = values.sum()
            fun standardCollectionAverage(values: Collection<Double>): Double = values.average()
            fun badCollectionSum(badValues: Collection<Int>) = badValues.sum(1)
            fun badCollectionAverage(badValues: Collection<Int>) = badValues.average(1)
            fun MutableCollection<Int>.sum(marker: Int, action: (Int) -> String): String = action(marker)
            fun MutableCollection<Int>.average(marker: Int, action: (Int) -> String): String = action(marker)
            fun ownMutableCollectionSum(mutableValues: MutableCollection<Int>): String = mutableValues.sum(1) { it.toString() }
            fun ownMutableCollectionAverage(mutableValues: MutableCollection<Int>): String = mutableValues.average(2) { it.toString() }
            fun standardMutableCollectionSum(mutableValues: MutableCollection<Int>): Int = mutableValues.sum()
            fun standardMutableCollectionAverage(mutableValues: MutableCollection<Double>): Double = mutableValues.average()
            fun badMutableCollectionSum(badValues: MutableCollection<Int>) = badValues.sum(1)
            fun badMutableCollectionAverage(badValues: MutableCollection<Int>) = badValues.average(1)
            fun Collection<String>.sum(): String = "words"
            fun Collection<Boolean>.average(): String = "flags"
            fun MutableCollection<String>.sum(): String = "mutable words"
            fun MutableCollection<Boolean>.average(): String = "mutable flags"
            fun ownWords(words: Collection<String>): String = words.sum()
            fun ownFlags(words: Collection<Boolean>): String = words.average()
            fun ownMutableWords(mutableWords: MutableCollection<String>): String = mutableWords.sum()
            fun ownMutableFlags(mutableWords: MutableCollection<Boolean>): String = mutableWords.average()
            fun badCollectionWordSum(badValues: Collection<Boolean>) = badValues.sum()
            fun badCollectionWordAverage(badValues: Collection<String>) = badValues.average()
            fun badMutableWordSum(badValues: MutableCollection<Boolean>) = badValues.sum()
            fun badMutableWordAverage(badValues: MutableCollection<String>) = badValues.average()
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        var zeroArgumentCollectionCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver) {
                let receiverText = ctx.interner.resolve(receiverName)
                if receiverText == "badValues" {
                    invalidRanges.append(range)
                    #expect(ctx.errorDiagnostics.contains { error in
                        ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                            && error.primaryRange.map { range.contains($0.start.offset) } == true
                    })
                    continue
                }
                if ["values", "mutableValues"].contains(receiverText), arguments.isEmpty {
                    let expected = ctx.interner.resolve(name) == "sum" ? sema.types.intType : sema.types.doubleType
                    #expect(sema.bindings.exprType(for: id) == expected)
                    zeroArgumentCollectionCalls += 1
                    continue
                }
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["values", "mutableValues"].contains(ctx.interner.resolve(receiverName)) {
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                    Issue.record("Expected nominal extension receiver")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                let ownerName = ctx.interner.resolve(receiverName) == "mutableValues" ? "MutableCollection" : "Collection"
                #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ownerName])
            }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["words", "mutableWords"].contains(ctx.interner.resolve(receiverName)) {
                #expect(binding.parameterMapping.isEmpty)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                    Issue.record("Expected nominal extension receiver")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                let ownerName = ctx.interner.resolve(receiverName) == "mutableWords" ? "MutableCollection" : "Collection"
                #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ownerName])
            }
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.sum",
            "probe.average", "probe.average", "probe.average", "probe.average", "probe.average",
            "probe.sum", "probe.sum", "probe.sum", "probe.sum", "probe.sum", "probe.sum",
        ])
        #expect(zeroArgumentCollectionCalls == 4)
        #expect(invalidRanges.count == 8)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(range.start.offset) }
        })
    }
}

extension IterableSetOperationDeclarationTests {
    private var namedObservationDeclarations: String {
        """
        package kotlin.collections
        interface Set<out T> : Collection<T>
        interface MutableSet<T> : Set<T>, MutableCollection<T> { override fun iterator(): MutableIterator<T> }
        inline fun <T, C : Iterable<T>> C.onEach(action: (T) -> Unit): C = this
        inline fun <T, C : Iterable<T>> C.onEachIndexed(action: (Int, T) -> Unit): C = this
        """
    }

    @Test(arguments: ["Set", "Iterable", "Collection", "MutableCollection", "MutableSet", "Bag"])
    func rejectsNamedObservationCallbacksWithIncompatibleTypes(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        interface Bag<T> : Iterable<T>
        fun wrongElement(xs: \(receiver)<Int>, f: (String) -> Unit) = xs.onEach(f)
        fun wrongIndexedElement(xs: \(receiver)<Int>, f: (Int, String) -> Unit) = xs.onEachIndexed(f)
        fun wrongArity(xs: \(receiver)<Int>, f: (Int, Int) -> Unit) = xs.onEach(f)
        fun wrongIndexedArity(xs: \(receiver)<Int>, f: (Int) -> Unit) = xs.onEachIndexed(f)
        fun wrongReturn(xs: \(receiver)<Int>, f: (Int) -> Int) = xs.onEach(f)
        fun wrongIndexedReturn(xs: \(receiver)<Int>, f: (Int, Int) -> Int) = xs.onEachIndexed(f)
        """], expecting: [.error(count: 6)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 6)
    }

    @Test(arguments: ["Set", "Iterable", "Collection", "MutableCollection", "MutableSet", "Bag"])
    func namedObservationCallbacksPreserveReceiverReturnType(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        package probe
        interface Bag<T> : Iterable<T>
        fun direct(xs: \(receiver)<Int>, f: (Int) -> Unit): \(receiver)<Int> = xs.onEach(f)
        fun directIndexed(xs: \(receiver)<Int>, f: (Int, Int) -> Unit): \(receiver)<Int> = xs.onEachIndexed(f)
        fun wide(xs: \(receiver)<Int>, f: (Any) -> Unit): \(receiver)<Int> = xs.onEach(f)
        fun wideIndexed(xs: \(receiver)<Int>, f: (Int, Any) -> Unit): \(receiver)<Int> = xs.onEachIndexed(f)
        fun contextual(xs: \(receiver)<Int>): \(receiver)<Int> = xs.onEach { _: Int -> }
        fun contextualIndexed(xs: \(receiver)<Int>): \(receiver)<Int> = xs.onEachIndexed { _, _ -> }
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for name in ["onEach", "onEachIndexed"] {
            #expect(selected.filter { $0 == ["kotlin", "collections", name] }.count == 3)
        }
    }

    @Test(arguments: ["Set", "Iterable", "Collection", "MutableCollection", "MutableSet", "Bag"])
    func namedObservationCallbacksKeepLexicalOverloads(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        package probe
        interface Bag<T> : Iterable<T>
        fun \(receiver)<Int>.onEach(action: (String) -> Unit): String = "lexical"
        fun \(receiver)<Int>.onEachIndexed(action: (Int, String) -> Unit): String = "indexed"
        fun lexical(xs: \(receiver)<Int>, f: (String) -> Unit): String = xs.onEach(f)
        fun lexicalIndexed(xs: \(receiver)<Int>, f: (Int, String) -> Unit): String = xs.onEachIndexed(f)
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve)
        }
        for name in ["onEach", "onEachIndexed"] {
            #expect(selected.filter { $0 == ["probe", name] }.count == 1)
        }
    }
}

extension IterableSetOperationDeclarationTests {
    @Test(arguments: ["Set", "Iterable", "Collection", "MutableCollection", "MutableSet", "Bag"])
    func declaredObservationInfersContextAndCallableReferences(_ receiver: String) throws {
        let ctx = try semaContext(from: [namedObservationDeclarations, """
        interface Bag<T> : Iterable<T>
        fun consumeInt(v: Int) { val n: Int = v }
        fun consumeIndexedInt(i: Int, v: Int) { val n: Int = i + v }
        fun typed(v: \(receiver)<Int>): \(receiver)<Int> = v.onEach { x: Int -> val n: Int = x }
        fun implicit(v: \(receiver)<Int>): \(receiver)<Int> = v.onEachIndexed { i, x -> val n: Int = i + x }
        fun reference(v: \(receiver)<Int>): \(receiver)<Int> = v.onEach(::consumeInt)
        fun indexedReference(v: \(receiver)<Int>): \(receiver)<Int> = v.onEachIndexed(::consumeIndexedInt)
        fun escape(v: \(receiver)<Int>): Int { v.onEach { if (it > 0) return it }; return -1 }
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
        interface Bag<T> : Iterable<T>
        fun badEntry(e: String) {}
        fun wrongType(v: Bag<Int>) = v.onEach { entry: String -> val s: String = entry }
        fun wrongRef(v: Set<Int>) = v.onEach(::badEntry)
        fun wrongArity(v: Collection<Int>) = v.onEachIndexed { entry -> }
        """], expecting: [.error(count: 3)], includeStdlib: false)
    }

    @Test func noStdlibDoesNotManufactureObservationDeclaration() throws {
        _ = try semaContext(from: "fun bare(v: Iterable<Int>) = v.onEach { _: Int -> }",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "onEach")], includeStdlib: false)
    }
    @Test func safeObservationKeepsNullableReceiverBinding() throws {
        _ = try semaContext(from: [namedObservationDeclarations, """
        fun safe(v: Set<Int>?): Set<Int>? = v?.onEach { x -> val n: Int = x }
        fun indexed(v: Iterable<Int>?): Iterable<Int>? = v?.onEachIndexed { i, x -> val n: Int = i + x }
        """], includeStdlib: false)
    }

}
