@testable import CompilerCore
import Testing

@Suite
struct ProjectionCompositionTests {
    @Test
    func matchesPreviousSwiftCompositionForEveryPair() throws {
        _ = try #require(LeanParser.projectionCompositionTable())
        let types = TypeSystem()
        let int = types.make(.primitive(.int, .nonNull))
        let any = types.nullableAnyType
        let useSites: [TypeArg] = [.invariant(int), .out(any), .in(int), .star]
        let expectedRows: [(TypeVariance, [TypeSystem.Projection])] = [
            (.invariant, [.invariant(int), .out(any), .in(int), .star]),
            (.out, [.out(int), .out(any), .invalid, .star]),
            (.in, [.in(int), .invalid, .in(int), .star]),
        ]

        for (declaration, expected) in expectedRows {
            for (useSite, projection) in zip(useSites, expected) {
                #expect(types.composedProjection(declarationVariance: declaration, useSite: useSite) == projection)
            }
        }
    }
}
