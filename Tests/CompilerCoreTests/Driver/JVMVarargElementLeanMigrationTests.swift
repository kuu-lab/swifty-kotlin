import Testing
@testable import CompilerCore

@Suite("JVM vararg element Lean migration")
struct JVMVarargElementLeanMigrationTests {
    private func input(_ flags: [Bool], substitutionState: LeanJVMVarargElementSubstitutionState) -> JVMVarargElementSelectionInput {
        JVMVarargElementSelectionInput(
            hasBinding: flags[0],
            hasSignature: flags[1],
            varargIndexInBounds: flags[2],
            isVararg: flags[3],
            parameterTypeInBounds: flags[4],
            substitutionState: substitutionState
        )
    }

    private func legacy(_ flags: [Bool], substitutionState: LeanJVMVarargElementSubstitutionState) -> JVMVarargElementAction {
        guard flags.allSatisfy({ $0 }) else { return .erased }
        return switch substitutionState {
        case .unchanged: .erased
        case .changed: .specialized
        case .unknown: .needsSubstitution
        }
    }

    @Test("Lean action matches compatibility decision across fact and substitution matrices")
    func parityAcrossBooleanMatrix() throws {
        for mask in 0 ..< 32 {
            let flags = (0 ..< 5).map { mask & (1 << $0) != 0 }
            for substitutionState in LeanJVMVarargElementSubstitutionState.allCases {
                let row = input(flags, substitutionState: substitutionState)
                let actual = try #require(LeanParser.jvmVarargElementAction(row), "Lean binding unavailable")
                #expect(actual == legacy(flags, substitutionState: substitutionState), "flags \(flags) state \(substitutionState)")
            }
        }
    }

    @Test("Substitution is requested only after complete vararg signature facts")
    func incompleteFactsDoNotRequestSubstitution() throws {
        for omittedBit in 0 ..< 5 {
            var flags = Array(repeating: true, count: 5)
            flags[omittedBit] = false
            #expect(try #require(LeanParser.jvmVarargElementAction(input(flags, substitutionState: .unknown))) == .erased)
        }
        #expect(try #require(LeanParser.jvmVarargElementAction(input(Array(repeating: true, count: 5), substitutionState: .unknown))) == .needsSubstitution)
    }

    @Test("Spread arrays are copied only when the physical component is a reference")
    func spreadCopyMatrix() throws {
        for spread in [false, true] {
            for componentIsReference in [false, true] {
                let actual = try #require(
                    LeanParser.jvmVarargCopiesSpreadArray(spread: spread, componentIsReference: componentIsReference) as Bool?,
                    "Lean binding unavailable"
                )
                #expect(actual == (spread && componentIsReference), "spread \(spread) reference \(componentIsReference)")
            }
        }
    }
}
