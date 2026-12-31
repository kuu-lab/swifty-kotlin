@testable import CompilerCore
import Testing

@Suite
struct ClassUpperBoundBindingTests {
    @Test(arguments: [0, 1])
    func noPairSkipsBothQueries(count: Int) {
        let diagnostics = DiagnosticEngine()
        var queries = 0
        let result = LeanParser.firstConflictingClassUpperBounds(
            count: count, diagnostics: diagnostics, at: nil,
            kindAt: { _ in
                queries += 1
                return .classType
            },
            isSubtype: { _, _ in
                queries += 1
                return false
            }
        )
        #expect(result == nil)
        #expect(queries == 0)
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func firstConflictUsesOriginalIndicesAndStopsFurtherSubtypeChecks() throws {
        let kinds: [LeanParser.UpperBoundKind] = [
            .other, .primitive, .interfaceType, .stringStruct, .classType, .classType,
        ]
        let diagnostics = DiagnosticEngine()
        var read: [Int] = []
        var probes: [[Int]] = []
        let result = try #require(LeanParser.firstConflictingClassUpperBounds(
            count: kinds.count, diagnostics: diagnostics, at: nil,
            kindAt: { index in
                read.append(index)
                return kinds[index]
            },
            isSubtype: { left, right in
                probes.append([left, right])
                return (left == 1 && right == 3) || (left == 4 && right == 1)
            }
        ))
        #expect(read == Array(kinds.indices))
        #expect(probes == [[1, 3], [1, 4], [4, 1], [1, 5], [5, 1]])
        #expect(result.left == 1)
        #expect(result.right == 5)
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func comparableBoundsReturnNoConflictOrDiagnostic() {
        let diagnostics = DiagnosticEngine()
        var probes: [[Int]] = []
        let result = LeanParser.firstConflictingClassUpperBounds(
            count: 3, diagnostics: diagnostics, at: nil,
            kindAt: { $0 == 1 ? .interfaceType : .classType },
            isSubtype: { left, right in
                probes.append([left, right])
                return left > right
            }
        )
        #expect(result == nil)
        #expect(probes == [[0, 2], [2, 0]])
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
