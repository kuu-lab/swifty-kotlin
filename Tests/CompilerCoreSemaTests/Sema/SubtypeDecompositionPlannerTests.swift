import Testing
@testable import CompilerCore

@Suite("Subtype decomposition planner")
struct SubtypeDecompositionPlannerTests {
    private typealias Shape = LeanSubtypeDecompositionPlanner.SubtypeShape
    private typealias Decomposition = LeanSubtypeDecompositionPlanner.Decomposition

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        func fallback(rightIsNullable: Bool, shape: Shape) -> Decomposition {
            switch shape {
            case .typeParamNonNull:
                return rightIsNullable ? .subtypeToVar : .varToVar
            case .nothingNullable:
                return rightIsNullable ? .nothingToVar : .subtypeToVar
            case .typeParamOther, .other:
                return rightIsNullable ? .nonNullSubtypeToVar : .subtypeToVar
            }
        }
        for nullable in [false, true] {
            for shapeRaw: UInt64 in 0..<4 {
                let shape = Shape(rawValue: shapeRaw) ?? .other
                let lean = LeanSubtypeDecompositionPlanner.decide(rightIsNullable: nullable, shape: shape)
                #expect(lean == fallback(rightIsNullable: nullable, shape: shape),
                        "nullable \(nullable) shape \(shapeRaw)")
            }
        }
    }

    @Test("Variable inequality requires both sides non-null and bottom bound only for nullable")
    func structuralProperties() {
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: false, shape: .typeParamNonNull) == .varToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: true, shape: .nothingNullable) == .nothingToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: false, shape: .nothingNullable) == .subtypeToVar)
        #expect(LeanSubtypeDecompositionPlanner.decide(rightIsNullable: true, shape: .other) == .nonNullSubtypeToVar)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = SubtypeDecompositionScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(SubtypeDecompositionScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = SubtypeDecompositionScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(SubtypeDecompositionInput(rightIsNullable: 0, shape: 0))?.tag == 0)
    }

}
