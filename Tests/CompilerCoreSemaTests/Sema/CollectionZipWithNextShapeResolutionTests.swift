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
        fun badTransform(badValues: Collection<Int>, transform: (Int) -> String) = badValues.zipWithNext(transform)
        fun badScalar(badValues: Collection<Int>) = badValues.zipWithNext(true)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "zipWithNext"
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480", "KSWIFTK-TYPE-0001"].contains(error.code)
                        && error.primaryRange.map { range.contains($0.start.offset) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver) {
                #expect(binding.parameterMapping == [0: 0])
                if ctx.interner.resolve(receiverName) == "standardValues" {
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
                } else {
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                }
            }
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
        #expect(invalidRanges.count == 2)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(range.start.offset) }
        })
    }
}
