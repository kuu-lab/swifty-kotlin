import Testing
@testable import CompilerCore

@Suite("JVM vararg element Lean migration")
struct JVMVarargElementLeanMigrationTests {
    private func input(_ flags: [Bool], substitutionState: UInt8) -> JVMVarargElementSelectionInput {
        JVMVarargElementSelectionInput(
            hasBinding: flags[0] ? 1 : 0,
            hasSignature: flags[1] ? 1 : 0,
            varargIndexInBounds: flags[2] ? 1 : 0,
            isVararg: flags[3] ? 1 : 0,
            parameterTypeInBounds: flags[4] ? 1 : 0,
            substitutionState: substitutionState
        )
    }

    @Test("Substitution is requested only after complete vararg signature facts")
    func incompleteFactsDoNotRequestSubstitution() throws {
        for omittedBit in 0 ..< 5 {
            var flags = Array(repeating: true, count: 5)
            flags[omittedBit] = false
            #expect(try #require(LeanParser.jvmVarargElementAction(input(flags, substitutionState: UInt8.max))) == .erased)
        }
        #expect(try #require(LeanParser.jvmVarargElementAction(input(Array(repeating: true, count: 5), substitutionState: UInt8.max))) == .needsSubstitution)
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
