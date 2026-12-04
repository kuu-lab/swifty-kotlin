@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension UseSiteProjectionConflictTests {
    @Test
    func aliasSubstitutionsPreserveDiagnosticCountAndOrder() throws {
        let source = """
        class Source<out T>
        class Box<T>
        typealias Leaf<T> = Box<out T>
        typealias Middle<T> = Leaf<in T>
        typealias Outer<T> = Middle<out T>

        fun conflict(value: Outer<in Source<in Int>>) {}
        fun star(value: Outer<*>) {}
        """
        let code = "KSWIFTK-SEMA-PROJECTION-CONFLICT"
        let aliasConflict = "Conflicting projections in typealias expansion."
        let declarationConflict = "Projection conflicts with the declaration-site variance of 'Source'."
        let context = try semaContext(
            from: source,
            expecting: [
                .error(code, containing: aliasConflict, count: 2),
                .error(code, containing: declarationConflict),
            ],
            includeStdlib: false
        )
        let errors = context.errorDiagnostics
        #expect(errors.map(\.message) == [aliasConflict, declarationConflict, aliasConflict])
        #expect(errors.compactMap(\.primaryRange).map { [$0.start.offset, $0.end.offset] }
            == [[64, 96], [133, 181], [133, 181]])
    }

    @Test
    func leanSubstitutionKeepsTheProjectionAtTheCycleBoundary() throws {
        let result = try #require(LeanParser.runScan(ProjectionSubstitutionInput(steps: [
            TypeProjectionTag.invariant.substitutionStep(next: 1),
            TypeProjectionTag.out.substitutionStep(next: 2),
            TypeProjectionTag.in.substitutionStep(next: 1),
            TypeProjectionTag.star.substitutionStep(next: 0),
        ])))
        #expect(result.terminal == 2)
        #expect(result.projection == TypeProjectionTag.out.rawValue)
        #expect(result.conflicts == 1)
    }
}
