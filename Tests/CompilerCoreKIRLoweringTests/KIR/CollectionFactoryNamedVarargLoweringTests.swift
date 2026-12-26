@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFactoryNamedVarargLoweringTests {
    @Test func namedArrayUsesTheSamePackingAsExplicitSpread() throws {
        let fixtures: [(String, String, String, String)] = [
            ("setOf", "elements", "Int", "Set<Int>"),
            ("mutableSetOf", "elements", "Int", "MutableSet<Int>"),
            ("listOfNotNull", "elements", "String?", "List<String>"),
            ("mutableListOf", "elements", "Int", "MutableList<Int>"),
            ("hashMapOf", "pairs", "Pair<String, Int>", "HashMap<String, Int>"),
            ("linkedMapOf", "pairs", "Pair<String, Int>", "LinkedHashMap<String, Int>"),
            ("arrayListOf", "elements", "Int", "ArrayList<Int>"),
            ("setOfNotNull", "elements", "String?", "Set<String>"),
            ("hashSetOf", "elements", "Int", "HashSet<Int>"),
            ("linkedSetOf", "elements", "Int", "LinkedHashSet<Int>"),
            ("mutableMapOf", "pairs", "Pair<String, Int>", "MutableMap<String, Int>"),
            ("mapOf", "pairs", "Pair<String, Int>", "Map<String, Int>"),
            ("listOf", "elements", "Int", "List<Int>"),
        ]
        let cases = fixtures.enumerated().map { index, fixture in
            let (factory, label, element, result) = fixture
            return """
            fun named\(index)(xs: Array<\(element)>): \(result) = \(factory)(\(label) = xs)
            fun spread\(index)(xs: Array<\(element)>): \(result) = \(factory)(*xs)
            """
        }.joined(separator: "\n")
        let ctx = try kirContext(from: cases, includeStdlib: true)
        let module = try #require(ctx.kir)
        // Compare the actual emitted call structure, without pinning any
        // internal runtime name. Equivalent argument forms must pack alike.
        func calls(_ name: String) throws -> [String] {
            try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
                .compactMap { instruction in
                    guard case let .call(_, callee, args, _, _, _, _, _) = instruction else { return nil }
                    return "\(ctx.interner.resolve(callee))/\(args.count)"
                }
        }
        for index in fixtures.indices {
            let named = try calls("named\(index)")
            let spread = try calls("spread\(index)")
            #expect(!named.isEmpty)
            #expect(named == spread, "Factory \(fixtures[index].0)")
        }
    }
}
