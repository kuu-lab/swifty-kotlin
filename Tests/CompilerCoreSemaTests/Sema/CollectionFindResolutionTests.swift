@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFindResolutionTests {
    @Test func resolvesPredicatesFromOrdinaryReceiverTypes() throws {
        let ctx = try semaContext(from: """
        class Payload(val accepted: Boolean)
        fun first(items: Iterable<List<Payload>>): List<Payload>? =
            items.find { it[0].accepted }
        fun last(items: List<Payload?>): Payload? =
            items.findLast { it?.accepted == true }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, fileName) in [("find", "Iterables.kt"), ("findLast", "ListSearchHOF.kt")] {
            let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
                return ctx.interner.resolve(callee) == name
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/\(fileName)")
        }
    }

    @Test(arguments: ["find", "findLast"])
    func rejectsMissingPredicate(_ name: String) throws {
        _ = try semaContext(from: """
        fun probe(items: List<Int>) = items.\(name)()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}
