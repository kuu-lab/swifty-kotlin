@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionZipWithNextShapeResolutionTests {
    @Test(arguments: [
        "listOf(1, 2).zipWithNext<String>()",
        "sequenceOf(1, 2).zipWithNext<String>()",
        "listOf(1, 2).zipWithNext(1, 2)",
        "sequenceOf(1, 2).zipWithNext(1, 2)",
    ])
    func rejectsInapplicableDeclaredOverloads(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func resolvesExplicitPairAndLexicalOverloadShapes() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.zipWithNext(a: Int, b: Int): String = "list:" + (a+b)
        fun Sequence<Int>.zipWithNext(a: Int, b: Int): String = "seq:" + (a+b)
        fun listOwn(): String = listOf(1,2).zipWithNext(1,2)
        fun sequenceOwn(): String = sequenceOf(1,2).zipWithNext(2,3)
        fun listPair(): List<Pair<Int,Int>> = listOf(1,2).zipWithNext<Int>()
        fun sequencePair(): Sequence<Pair<Int,Int>> = sequenceOf(1,2).zipWithNext<Int>()
        fun Collection<Int>.zipWithNext(marker: Int): String = marker.toString()
        fun Collection<Int>.zipWithNext(transform: (String, String) -> String): String = transform("a", "b")
        fun standard(standardValues: Collection<Int>, transform: (Int, Int) -> String): List<String> =
            standardValues.zipWithNext(transform)
        fun typed(typedValues: Collection<Int>, transform: (String, String) -> String): String =
            typedValues.zipWithNext(transform)
        fun scalar(scalarValues: Collection<Int>): String = scalarValues.zipWithNext(7)
        fun unaryTransform(unaryValues: Collection<Int>, transform: (Int) -> String): String = unaryValues.zipWithNext(transform)
        fun badScalar(badValues: Collection<Int>) = badValues.zipWithNext(true)
        fun MutableList<Int>.zipWithNext(marker: Int): String = marker.toString()
        fun MutableList<Int>.zipWithNext(transform: (String, String) -> String): String = transform("a", "b")
        fun standardMutableList(standardValues: MutableList<Int>, transform: (Int, Int) -> String): List<String> = standardValues.zipWithNext(transform)
        fun typedMutableList(typedMutableListValues: MutableList<Int>, transform: (String, String) -> String): String = typedMutableListValues.zipWithNext(transform)
        fun scalarMutableList(scalarMutableListValues: MutableList<Int>): String = scalarMutableListValues.zipWithNext(7)
        fun contextualMutableList(contextualValues: MutableList<Int>): List<String> = contextualValues.zipWithNext { a: Int, b: Int -> (a - b).toString() }
        fun unaryTransformMutableList(unaryValues: MutableList<Int>, transform: (Int) -> String): String = unaryValues.zipWithNext(transform)
        fun badScalarMutableList(badValues: MutableList<Int>) = badValues.zipWithNext(true)
        fun MutableSet<Int>.zipWithNext(marker: Int): String = marker.toString()
        fun MutableSet<Int>.zipWithNext(transform: (String, String) -> String): String = transform("a", "b")
        fun standardMutableSet(standardValues: MutableSet<Int>, transform: (Int, Int) -> String): List<String> = standardValues.zipWithNext(transform)
        fun typedMutableSet(typedMutableSetValues: MutableSet<Int>, transform: (String, String) -> String): String = typedMutableSetValues.zipWithNext(transform)
        fun scalarMutableSet(scalarMutableSetValues: MutableSet<Int>): String = scalarMutableSetValues.zipWithNext(7)
        fun contextualMutableSet(contextualValues: MutableSet<Int>): List<String> = contextualValues.zipWithNext { a: Int, b: Int -> (a - b).toString() }
        fun unaryTransformMutableSet(unaryValues: MutableSet<Int>, transform: (Int) -> String): String = unaryValues.zipWithNext(transform)
        fun badScalarMutableSet(badValues: MutableSet<Int>) = badValues.zipWithNext(true)
        fun MutableCollection<Int>.zipWithNext(marker: Int): String = marker.toString()
        fun MutableCollection<Int>.zipWithNext(transform: (String, String) -> String): String = transform("a", "b")
        fun standardMutableCollection(standardValues: MutableCollection<Int>, transform: (Int, Int) -> String): List<String> = standardValues.zipWithNext(transform)
        fun typedMutableCollection(typedMutableCollectionValues: MutableCollection<Int>, transform: (String, String) -> String): String = typedMutableCollectionValues.zipWithNext(transform)
        fun scalarMutableCollection(scalarMutableCollectionValues: MutableCollection<Int>): String = scalarMutableCollectionValues.zipWithNext(7)
        fun contextualMutableCollection(contextualValues: MutableCollection<Int>): List<String> = contextualValues.zipWithNext { a: Int, b: Int -> (a - b).toString() }
        fun unaryTransformMutableCollection(unaryValues: MutableCollection<Int>, transform: (Int) -> String): String = unaryValues.zipWithNext(transform)
        fun badScalarMutableCollection(badValues: MutableCollection<Int>) = badValues.zipWithNext(true)
        fun unaryFactory(): (Int) -> String = { it.toString() }
        fun binaryFactory(): (Int, Int) -> String = { a, b -> (a - b).toString() }
        fun zeroFactory(): () -> String = { "zero" }
        fun Collection<Int>.zipWithNext(transform: (Int) -> String): String = transform(1)
        fun Sequence<Int>.zipWithNext(transform: (Int) -> String): String = transform(1)
        fun collectionFactory(factoryCollectionValues: Collection<Int>): String = factoryCollectionValues.zipWithNext(unaryFactory())
        fun sequenceFactory(factorySequenceValues: Sequence<Int>): String = factorySequenceValues.zipWithNext(unaryFactory())
        fun standardCollectionFactory(standardValues: Collection<Int>): List<String> = standardValues.zipWithNext(binaryFactory())
        fun standardSequenceFactory(standardValues: Sequence<Int>): Sequence<String> = standardValues.zipWithNext(binaryFactory())
        fun badCollectionFactory(badValues: Collection<Int>) = badValues.zipWithNext(zeroFactory())
        fun badSequenceFactory(badValues: Sequence<Int>) = badValues.zipWithNext(zeroFactory())
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        var contextualCalls = 0
        var unaryCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "zipWithNext"
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                let errors = ctx.errorDiagnostics.filter { error in
                    error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                }
                #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473"])
                #expect(sema.bindings.callBinding(for: id) == nil)
                continue
            }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "contextualValues" {
                let result = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(classType) = sema.types.kind(of: result) else {
                    Issue.record("Expected List<String> result")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "List"])
                #expect(classType.args == [.invariant(sema.types.stringType)])
                contextualCalls += 1
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver) {
                #expect(binding.parameterMapping == [0: 0])
                if ctx.interner.resolve(receiverName) == "unaryValues" {
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", "zipWithNext"])
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(owner) = sema.types.kind(of: receiverType) else {
                        Issue.record("Expected ordinary Collection extension receiver")
                        continue
                    }
                    let nominal = try #require(sema.symbols.symbol(owner.classSymbol))
                    #expect(nominal.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Collection"])
                    let parameter = try #require(signature.parameterTypes.first)
                    guard case let .functionType(callback) = sema.types.kind(of: parameter) else {
                        Issue.record("Expected ordinary unary callback parameter")
                        continue
                    }
                    #expect(callback.params == [sema.types.intType])
                    #expect(callback.returnType == sema.types.stringType)
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                    unaryCalls += 1
                }
                if ctx.interner.resolve(receiverName) == "standardValues" {
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
                } else {
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                    let receiverText = ctx.interner.resolve(receiverName)
                    if ["factoryCollectionValues", "factorySequenceValues"].contains(receiverText) {
                        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                        let receiverType = try #require(signature.receiverType)
                        guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                            Issue.record("Expected nominal extension receiver")
                            continue
                        }
                        let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                        let expectedOwner = receiverText == "factorySequenceValues"
                            ? ["kotlin", "sequences", "Sequence"] : ["kotlin", "collections", "Collection"]
                        #expect(owner.fqName.map(ctx.interner.resolve) == expectedOwner)
                    }
                    for ownerName in ["MutableList", "MutableSet", "MutableCollection"]
                    where receiverText == "typed\(ownerName)Values" || receiverText == "scalar\(ownerName)Values" {
                        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                        let receiverType = try #require(signature.receiverType)
                        guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                            Issue.record("Expected nominal extension receiver")
                            continue
                        }
                        let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                        #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", ownerName])
                    }
                }
            }
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "kotlin.sequences.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
        #expect(contextualCalls == 3)
        #expect(unaryCalls == 4)
        #expect(invalidRanges.count == 6)
        #expect(ctx.errorDiagnostics.count == 6)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }
}
