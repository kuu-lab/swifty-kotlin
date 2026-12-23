@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceDestinationOverloadResolutionTests {
    @Test
    func preservesConcreteDestinationAndNamedBinding() throws {
        let ctx = try semaContext(from: """
        fun collect(values: Sequence<Int>, destination: MutableSet<Number>): MutableSet<Number> =
            values.toCollection(destination = destination)
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            if case let .memberCall(_, name, _, _, _) = expression {
                return ctx.interner.resolve(name) == "toCollection"
            }
            return false
        }
        let id = try #require(ids.first)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(selected.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "toCollection"])
        #expect(binding.parameterMapping == [0: 0])
        let collect = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("collect")]))
        #expect(sema.bindings.exprType(for: id) == sema.symbols.functionSignature(for: collect)?.returnType)
    }

    @Test(arguments: [false, true])
    func rejectsUnknownLabelAndIncompatibleTypedDestination(incompatibleType: Bool) throws {
        let label = incompatibleType ? "destination" : "unknown"
        let destinationType = incompatibleType ? "String" : "Int"
        _ = try semaContext(from: """
        fun invalid(values: Sequence<Int>, destination: MutableList<\(destinationType)>) =
            values.toCollection(\(label) = destination)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Sequence"])
    func rejectsInapplicableBundledDestinationsEvenForNestedFactories(receiver: String) throws {
        _ = try semaContext(from: """
        fun wrongLabel(values: \(receiver)<Int>) =
            values.toCollection(wrong = mutableListOf<Int>())
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        _ = try semaContext(from: """
        fun incompatible(values: \(receiver)<Int>) =
            values.toCollection(destination = mutableListOf<String>())
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
