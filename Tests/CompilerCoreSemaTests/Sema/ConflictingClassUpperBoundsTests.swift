@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConflictingClassUpperBoundsTests {
    @Test
    func classifiesBeforeComparingAndStopsAtFirstConflict() throws {
        enum Query: Equatable {
            case kind(Int)
            case subtype(Int, Int)
        }

        let kinds: [LeanParser.UpperBoundKind] = [
            .other, .classType, .interfaceType, .primitive, .stringStruct, .classType, .primitive,
        ]
        let diagnostics = DiagnosticEngine()
        var queries: [Query] = []
        let conflict = try #require(LeanParser.firstConflictingClassUpperBounds(
            count: kinds.count,
            diagnostics: diagnostics,
            at: nil,
            kindAt: { index in
                queries.append(.kind(index))
                return kinds[index]
            },
            isSubtype: { left, right in
                queries.append(.subtype(left, right))
                return (left == 1 && right != 4) || (left == 4 && right == 1)
            }
        ))

        #expect(!diagnostics.hasError)
        #expect(conflict.left == 3)
        #expect(conflict.right == 4)
        #expect(queries == kinds.indices.map(Query.kind) + [
            .subtype(1, 3), .subtype(1, 4), .subtype(4, 1), .subtype(1, 5), .subtype(1, 6),
            .subtype(3, 4), .subtype(4, 3),
        ])
    }

    @Test(arguments: [
        [] as [LeanParser.UpperBoundKind],
        [.classType],
        [.interfaceType, .other, .stringStruct],
    ])
    func skipsSubtypeQueriesWithFewerThanTwoClassLikeBounds(kinds: [LeanParser.UpperBoundKind]) {
        let diagnostics = DiagnosticEngine()
        var inspectedKinds: [Int] = []
        let conflict = LeanParser.firstConflictingClassUpperBounds(
            count: kinds.count,
            diagnostics: diagnostics,
            at: nil,
            kindAt: { index in
                inspectedKinds.append(index)
                return kinds[index]
            },
            isSubtype: { _, _ in
                Issue.record("Unexpected subtype query")
                return false
            }
        )

        #expect(conflict == nil)
        #expect(!diagnostics.hasError)
        #expect(inspectedKinds == (kinds.count > 1 ? Array(kinds.indices) : []))
    }

    @Test
    func reportsTheFirstIncomparablePairInDeclarationOrder() throws {
        let ctx = try semaContext(
            from: """
            interface Marker
            open class Base
            class Derived : Base()
            class Unrelated
            class Later

            fun <T> validate(value: T): T
                where T : Base, T : Marker, T : Derived, T : Unrelated, T : Later = value
            """,
            expecting: [.error("KSWIFTK-SEMA-0305", containing: "'Base' and 'Unrelated'")],
            includeStdlib: false
        )

        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0305", severity: .error).count == 1)
    }
}
