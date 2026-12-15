import Testing
@testable import CompilerCore

@Suite("JVM vararg element Lean migration")
struct JVMVarargElementLeanMigrationTests {
    private func input(
        _ flags: [Bool],
        substitutionState: LeanBindings.JVMVarargElement.SubstitutionState
    ) -> JVMVarargElementSelectionInput {
        JVMVarargElementSelectionInput(
            hasBinding: flags[0],
            hasSignature: flags[1],
            varargIndexInBounds: flags[2],
            isVararg: flags[3],
            parameterTypeInBounds: flags[4],
            substitutionState: substitutionState
        )
    }

    @Test("Lean action decodes every substitution state and an incomplete fact row")
    func decodesSubstitutionStatesAndIncompleteFacts() throws {
        let complete = Array(repeating: true, count: 5)
        let cases: [([Bool], LeanBindings.JVMVarargElement.SubstitutionState, JVMVarargElementAction)] = [
            (complete, .unchanged, .erased),
            (complete, .changed, .specialized),
            (complete, .unknown, .needsSubstitution),
            ([true, true, false, true, true], .unknown, .erased),
        ]
        for (flags, substitutionState, expected) in cases {
            let actual = try #require(LeanParser.jvmVarargElementAction(input(flags, substitutionState: substitutionState)), "Lean binding unavailable")
            #expect(actual == expected, "flags \(flags) state \(substitutionState)")
        }
    }
    @Test("Spread arrays are copied only when the physical component is a reference")
    func spreadCopyMatrix() throws {
        for componentIsReference in [false, true] {
            let actual = try #require(
                LeanParser.jvmVarargCopiesSpreadArray(spread: true, componentIsReference: componentIsReference) as Bool?,
                "Lean binding unavailable"
            )
            #expect(actual == componentIsReference, "reference \(componentIsReference)")
        }
    }
}
