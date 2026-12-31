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
            fun Collection<Int>.sumOf(marker: Int): String = marker.toString()
            fun MutableCollection<Int>.sumOf(marker: Int): String = marker.toString()
            fun MutableSet<Int>.sumOf(marker: Int): String = marker.toString()
            fun scalarCollection(collectionValues: Collection<Int>): String = collectionValues.sumOf(7)
            fun scalarMutableCollection(mutableCollectionValues: MutableCollection<Int>): String = mutableCollectionValues.sumOf(7)
            fun scalarMutableSet(mutableSetValues: MutableSet<Int>): String = mutableSetValues.sumOf(7)
            fun badCollection(badValues: Collection<Int>) = badValues.sumOf(true)
            fun badMutableCollection(badValues: MutableCollection<Int>) = badValues.sumOf(true)
            fun badMutableSet(badValues: MutableSet<Int>) = badValues.sumOf(true)
            fun contextualCollection(contextualValues: Collection<Int>): Int = contextualValues.sumOf { it }
            fun contextualMutableCollection(contextualValues: MutableCollection<Int>): Int = contextualValues.sumOf { it }
            fun contextualMutableSet(contextualValues: MutableSet<Int>): Int = contextualValues.sumOf { it }
            fun List<Int>.sumOf(marker: Int): String = marker.toString()
            fun MutableList<Int>.sumOf(marker: Int): String = marker.toString()
            fun Set<Int>.sumOf(marker: Int): String = marker.toString()
            fun scalarList(listValues: List<Int>): String = listValues.sumOf(7)
            fun scalarMutableList(mutableListValues: MutableList<Int>): String = mutableListValues.sumOf(7)
            fun scalarSet(setValues: Set<Int>): String = setValues.sumOf(7)
            fun badList(badValues: List<Int>) = badValues.sumOf(true)
            fun badMutableList(badValues: MutableList<Int>) = badValues.sumOf(true)
            fun badSet(badValues: Set<Int>) = badValues.sumOf(true)
            fun contextualList(contextualValues: List<Int>): Int = contextualValues.sumOf { it }
            fun contextualMutableList(contextualValues: MutableList<Int>): Int = contextualValues.sumOf { it }
            fun contextualSet(contextualValues: Set<Int>): Int = contextualValues.sumOf { it }
            fun Collection<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedCollection(collectionValues: Collection<Int>, operation: (Int, Int) -> Int): String = collectionValues.sumOf(operation)
            fun badNamedCollection(badValues: Collection<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedCollection(contextualValues: Collection<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            fun MutableCollection<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedMutableCollection(mutableCollectionValues: MutableCollection<Int>, operation: (Int, Int) -> Int): String = mutableCollectionValues.sumOf(operation)
            fun badNamedMutableCollection(badValues: MutableCollection<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedMutableCollection(contextualValues: MutableCollection<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            fun MutableSet<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedMutableSet(mutableSetValues: MutableSet<Int>, operation: (Int, Int) -> Int): String = mutableSetValues.sumOf(operation)
            fun badNamedMutableSet(badValues: MutableSet<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedMutableSet(contextualValues: MutableSet<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            fun List<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedList(listValues: List<Int>, operation: (Int, Int) -> Int): String = listValues.sumOf(operation)
            fun badNamedList(badValues: List<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedList(contextualValues: List<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            fun MutableList<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedMutableList(mutableListValues: MutableList<Int>, operation: (Int, Int) -> Int): String = mutableListValues.sumOf(operation)
            fun badNamedMutableList(badValues: MutableList<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedMutableList(contextualValues: MutableList<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            fun Set<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
            fun namedSet(setValues: Set<Int>, operation: (Int, Int) -> Int): String = setValues.sumOf(operation)
            fun badNamedSet(badValues: Set<Int>, operation: () -> Int) = badValues.sumOf(operation)
            fun unaryNamedSet(contextualValues: Set<Int>, operation: (Int) -> Int): Int = contextualValues.sumOf(operation)
            """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var originalRanges: [SourceRange] = []
        var invalidRanges: [SourceRange] = []
        var lexicalOwners: [String] = []
        var contextualCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            let member = ctx.interner.resolve(name)
            if ["union", "intersect", "subtract"].contains(member) {
                originalRanges.append(range)
                let expectedCode = member == "intersect" ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0002"
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(ctx.errorDiagnostics.filter { $0.primaryRange == range }.map(\.code) == [expectedCode])
                continue
            }
            guard member == "sumOf" else { continue }
            let receiverText = ctx.interner.resolve(receiverName)
            if receiverText == "badValues" {
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(ctx.errorDiagnostics.filter { $0.primaryRange == range }.map(\.code) == ["KSWIFTK-SEMA-0473"])
                invalidRanges.append(range)
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if receiverText == "contextualValues" {
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                contextualCalls += 1
                continue
            }
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["sumOf"])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiverType = try #require(signature.receiverType)
            guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                Issue.record("Expected nominal extension receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(classType.classSymbol))
            let expectedOwner: String = switch receiverText {
            case "collectionValues": "Collection"
            case "mutableCollectionValues": "MutableCollection"
            case "mutableSetValues": "MutableSet"
            case "listValues": "List"
            case "mutableListValues": "MutableList"
            case "setValues": "Set"
            default: ""
            }
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", expectedOwner])
            lexicalOwners.append(expectedOwner)
        }
        #expect(originalRanges.count == 3)
        #expect(ctx.errorDiagnostics.filter { diagnostic in
            diagnostic.primaryRange.map { site in originalRanges.contains { $0.contains(SourceRange(start: site.start, end: site.start)) } } == true
        }.count == 3)
        #expect(lexicalOwners.sorted() == [
            "Collection", "Collection", "List", "List", "MutableCollection", "MutableCollection",
            "MutableList", "MutableList", "MutableSet", "MutableSet", "Set", "Set",
        ])
        #expect(contextualCalls == 12)
        #expect(invalidRanges.count == 12)
        #expect(ctx.errorDiagnostics.count == originalRanges.count + invalidRanges.count)
        #expect(ctx.errorDiagnostics.allSatisfy { diagnostic in
            diagnostic.primaryRange.map { site in
                (originalRanges + invalidRanges).contains { $0.contains(SourceRange(start: site.start, end: site.start)) }
            } == true
        })
    }

    @Test
    func preservesWideningNamedArgumentsAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
            fun List<Int>.union(other: String): String = other
            fun MutableSet<Int>.sum(marker: Int, action: (Int) -> String): String = action(marker)
            fun MutableSet<Int>.average(marker: Int, action: (Int) -> String): String = action(marker)
            fun ownMutableSum(values: MutableSet<Int>): String = values.sum(1) { it.toString() }
            fun ownMutableAverage(values: MutableSet<Int>): String = values.average(2) { it.toString() }
            fun standardMutableSum(values: MutableSet<Int>): Int = values.sum()
            fun standardMutableAverage(values: MutableSet<Double>): Double = values.average()
            fun badMutableSum(badValues: MutableSet<Int>) = badValues.sum(1)
            fun badMutableAverage(badValues: MutableSet<Int>) = badValues.average(1)
            fun MutableSet<String>.sum(): String = "words"
            fun MutableSet<Boolean>.average(): String = "flags"
            fun ownWordSum(words: MutableSet<String>): String = words.sum()
            fun ownWordAverage(words: MutableSet<Boolean>): String = words.average()
            fun badWordSum(badValues: MutableSet<Boolean>) = badValues.sum()
            fun badWordAverage(badValues: MutableSet<String>) = badValues.average()
            fun Set<Boolean>.average(): String = "set flags"
            fun ownSetAverage(flags: Set<Boolean>): String = flags.average()
            fun standardSetAverage(values: Set<Double>): Double = values.average()
            fun badSetAverage(badValues: Set<String>) = badValues.average()
            fun check(list: List<Int>, set: Set<Number?>, optional: Set<Number?>?) {
                val joined: Set<Number?> = list.union(other = set)
                val common: Set<Number?> = list intersect set
                val remainder: Set<Number?>? = optional?.subtract(other = list)
                val lexical: String = list.union(other = "local")
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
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
        let ast = try #require(ctx.ast)
        var lexicalTargets: [String] = []
        var zeroArgumentCalls = 0
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name)),
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            if ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
            } else if ["words", "flags"].contains(ctx.interner.resolve(receiverName)) {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                lexicalTargets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
                #expect(binding.parameterMapping.isEmpty)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                    Issue.record("Expected nominal Set or MutableSet extension receiver")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                let ownerName = ctx.interner.resolve(receiverName) == "flags" ? "Set" : "MutableSet"
                #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ownerName])
            } else if arguments.isEmpty {
                let expected = ctx.interner.resolve(name) == "sum" ? sema.types.intType : sema.types.doubleType
                #expect(sema.bindings.exprType(for: id) == expected)
                zeroArgumentCalls += 1
            } else {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                lexicalTargets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            }
        }
        #expect(lexicalTargets.sorted() == ["average", "average", "average", "sum", "sum"])
        #expect(zeroArgumentCalls == 3)
        #expect(invalidRanges.count == 5)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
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

    @Test func zeroArgumentSetAggregatesSelectInheritedNumericDeclarations() throws {
        let ctx = try semaContext(from: """
            package probe
            fun byteAverage(xs: Set<Byte>): Double = xs.average()
            fun shortAverage(xs: MutableSet<Short>): Double = xs.average()
            fun intAverage(xs: Set<Int>): Double = xs.average()
            fun longAverage(xs: MutableSet<Long>): Double = xs.average()
            fun floatAverage(xs: Set<Float>): Double = xs.average()
            fun doubleAverage(xs: MutableSet<Double>): Double = xs.average()
            fun intSum(xs: Set<Int>): Int = xs.sum()
            fun longSum(xs: MutableSet<Long>): Long = xs.sum()
            fun floatSum(xs: Set<Float>): Float = xs.sum()
            fun doubleSum(xs: MutableSet<Double>): Double = xs.sum()
            fun unsignedSum(xs: Set<UInt>): UInt = xs.sum()
            fun unsignedLongSum(xs: MutableSet<ULong>): ULong = xs.sum()
            fun nullableAverage(xs: MutableSet<Long>?): Double? = xs?.average()
            fun ownSum(lexical: Set<Any>): String {
                fun Set<Any>.sum(): String = "erased lexical"
                return lexical.sum()
            }
            fun ownAverage(lexical: MutableSet<Float>?): String? {
                fun MutableSet<Float>.average(): String = "float lexical"
                return lexical?.average()
            }
            fun badSetAnyAverage(bad: Set<Any>) = bad.average()
            fun badSetNullableAnyAverage(bad: Set<Any?>) = bad.average()
            fun badSetUnsignedAverage(bad: Set<UInt>) = bad.average()
            fun badMutableAnyAverage(bad: MutableSet<Any>) = bad.average()
            fun badMutableUnsignedAverage(bad: MutableSet<UInt>) = bad.average()
            fun badSetAnySum(bad: Set<Any>) = bad.sum()
            fun badMutableNullableAnySum(bad: MutableSet<Any?>) = bad.sum()
            """, expecting: [.error("KSWIFTK-SEMA-0024", count: 7)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var declared: [String] = []
        var lexical: [String] = []
        var invalid = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let receiver: ExprID
            let name: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(r, n, _, _, sr), let .safeMemberCall(r, n, _, _, sr):
                (receiver, name, range) = (r, n, sr)
            default: continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name)),
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { continue }
            if ctx.interner.resolve(receiverName) == "bad" {
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(ctx.errorDiagnostics.contains { error in
                    error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                invalid += 1
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
            let expected = if case .safeMemberCall = ast.arena.expr(id) {
                sema.types.makeNullable(signature.returnType)
            } else { signature.returnType }
            #expect(sema.bindings.exprType(for: id) == expected)
            if ctx.interner.resolve(receiverName) == "lexical" {
                #expect(signature.returnType == sema.types.stringType)
                lexical.append(ctx.interner.resolve(symbol.name))
                continue
            }
            #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ctx.interner.resolve(name)])
            let receiverType = try #require(signature.receiverType)
            guard case let .classType(classType) = sema.types.kind(of: receiverType),
                  let owner = sema.symbols.symbol(classType.classSymbol),
                  case let .invariant(element)? = classType.args.first
            else {
                Issue.record("Expected concrete inherited numeric receiver")
                continue
            }
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Iterable"])
            declared.append(ctx.interner.resolve(name) + ":" + sema.types.renderType(element))
        }
        #expect(declared.sorted() == [
            "average:Byte", "average:Double", "average:Float", "average:Int",
            "average:Long", "average:Long", "average:Short",
            "sum:Double", "sum:Float", "sum:Int", "sum:Long", "sum:UInt", "sum:ULong",
        ])
        #expect(lexical.sorted() == ["average", "sum"])
        #expect(invalid == 7)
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
            fun badCollectionAnyAverage(badValues: Collection<Any>) = badValues.average()
            fun badCollectionNullableAnyAverage(badValues: Collection<Any?>) = badValues.average()
            fun badCollectionUnsignedAverage(badValues: Collection<UInt>) = badValues.average()
            fun badMutableAnyAverage(badValues: MutableCollection<Any>) = badValues.average()
            fun badMutableUnsignedAverage(badValues: MutableCollection<UInt>) = badValues.average()
            fun badCollectionAnySum(badValues: Collection<Any>) = badValues.sum()
            fun badMutableNullableAnySum(badValues: MutableCollection<Any?>) = badValues.sum()
            fun byteAverage(values: Collection<Byte>): Double = values.average()
            fun shortAverage(mutableValues: MutableCollection<Short>): Double = mutableValues.average()
            fun intAverage(values: Collection<Int>): Double = values.average()
            fun longAverage(mutableValues: MutableCollection<Long>): Double = mutableValues.average()
            fun floatAverage(values: Collection<Float>): Double = values.average()
            fun longSum(values: Collection<Long>): Long = values.sum()
            fun floatSum(mutableValues: MutableCollection<Float>): Float = mutableValues.sum()
            fun doubleSum(values: Collection<Double>): Double = values.sum()
            fun unsignedSum(values: Collection<UInt>): UInt = values.sum()
            fun unsignedLongSum(mutableValues: MutableCollection<ULong>): ULong = mutableValues.sum()
            fun safeAverage(mutableValues: MutableCollection<Long>?): Double? = mutableValues?.average()
            fun Collection<Byte>.sum(): String = "byte lexical"
            fun MutableCollection<Float>.average(): String = "float lexical"
            fun ownByteSum(lexical: Collection<Byte>): String = lexical.sum()
            fun ownFloatAverage(lexical: MutableCollection<Float>): String = lexical.average()
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        var zeroArgumentCollectionCalls = 0
        var numericCollectionReceivers: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let receiver: ExprID
            let name: InternedString
            let arguments: [CallArgument]
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(r, n, _, a, sr), let .safeMemberCall(r, n, _, a, sr):
                (receiver, name, arguments, range) = (r, n, a, sr)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver) {
                let receiverText = ctx.interner.resolve(receiverName)
                if receiverText == "badValues" {
                    invalidRanges.append(range)
                    #expect(ctx.errorDiagnostics.contains { error in
                        ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                            && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                    continue
                }
                if ["values", "mutableValues"].contains(receiverText), arguments.isEmpty {
                    let binding = try #require(sema.bindings.callBinding(for: id))
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                    #expect(binding.parameterMapping.isEmpty)
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ctx.interner.resolve(name)])
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(classType) = sema.types.kind(of: receiverType),
                          let owner = sema.symbols.symbol(classType.classSymbol),
                          case let .invariant(element)? = classType.args.first
                    else {
                        Issue.record("Expected concrete inherited numeric receiver")
                        continue
                    }
                    #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Iterable"])
                    let result = try #require(sema.bindings.exprType(for: id))
                    let expected = if case .safeMemberCall = ast.arena.expr(id) {
                        sema.types.makeNullable(signature.returnType)
                    } else {
                        signature.returnType
                    }
                    #expect(result == expected)
                    numericCollectionReceivers.append(ctx.interner.resolve(name) + ":" + sema.types.renderType(element))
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
            "probe.average", "probe.average", "probe.average", "probe.average", "probe.average", "probe.average",
            "probe.sum", "probe.sum", "probe.sum", "probe.sum", "probe.sum", "probe.sum", "probe.sum",
        ])
        #expect(zeroArgumentCollectionCalls == 15)
        #expect(numericCollectionReceivers.sorted() == [
            "average:Byte", "average:Double", "average:Double", "average:Float",
            "average:Int", "average:Long", "average:Long", "average:Short",
            "sum:Double", "sum:Float", "sum:Int", "sum:Int", "sum:Long", "sum:UInt", "sum:ULong",
        ])
        #expect(invalidRanges.count == 15)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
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
        fun wrongSafe(v: Iterable<Int>?, f: (String) -> Unit) = v?.onEach(f)
        fun wrongSafeIndexed(v: Iterable<Int>?, f: (Int, String) -> Unit) = v?.onEachIndexed(f)
        fun wrongSafeArity(v: Iterable<Int>?, f: (Int, Int) -> Unit) = v?.onEach(f)
        fun wrongLabel(v: Iterable<Int>?, f: (Int) -> Unit) = v?.onEach(wrong = f)
        fun badFactory(f: (String) -> Unit): (String) -> Unit = f
        fun badIndexedFactory(f: (Int, String) -> Unit): (Int, String) -> Unit = f
        fun wrongFactory(v: Iterable<Int>, f: (String) -> Unit) = v.onEach(badFactory(f))
        fun wrongIndexedFactory(v: Iterable<Int>, f: (Int, String) -> Unit) = v.onEachIndexed(badIndexedFactory(f))
        fun wrongSafeFactory(v: Iterable<Int>?, f: (String) -> Unit) = v?.onEach(badFactory(f))
        """], expecting: [.error(count: 10)], includeStdlib: false)
    }

    @Test func noStdlibDoesNotManufactureObservationDeclaration() throws {
        _ = try semaContext(from: "fun bare(v: Iterable<Int>) = v.onEach { _: Int -> }",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "onEach")], includeStdlib: false)
    }
    @Test func safeObservationKeepsNullableReceiverBinding() throws {
        _ = try semaContext(from: [namedObservationDeclarations, """
        fun safe(v: Set<Int>?): Set<Int>? = v?.onEach { x -> val n: Int = x }
        fun indexed(v: Iterable<Int>?): Iterable<Int>? = v?.onEachIndexed { i, x -> val n: Int = i + x }
        fun factory(f: (Int) -> Unit): (Int) -> Unit = f
        fun indexedFactory(f: (Int, Int) -> Unit): (Int, Int) -> Unit = f
        fun directFactory(v: Iterable<Int>, f: (Int) -> Unit): Iterable<Int> = v.onEach(factory(f))
        fun safeFactory(v: Iterable<Int>?, f: (Int, Int) -> Unit): Iterable<Int>? = v?.onEachIndexed(indexedFactory(f))
        """], includeStdlib: false)
    }

}
