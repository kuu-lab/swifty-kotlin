import Foundation

extension LeanParser {
    typealias ConstraintSolutionCandidate = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    typealias ConstraintSolutionSubtype = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> UInt8
    typealias ConstraintSolutionEmit = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, UInt32, UInt32
    ) -> Void
    private typealias ConstraintSolutionSelection = @convention(c) (
        UnsafePointer<UInt64>?, Int, Int, UInt32, UnsafeMutableRawPointer,
        ConstraintSolutionCandidate, ConstraintSolutionCandidate,
        ConstraintSolutionSubtype, ConstraintSolutionEmit
    ) -> Int32

    private static let constraintSolutionSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_select_constraint_solutions", as: ConstraintSolutionSelection.self
    )

    static func selectConstraintSolutions(
        input: [UInt64],
        rowCount: Int,
        errorType: UInt32,
        context: UnsafeMutableRawPointer,
        lowerCandidate: ConstraintSolutionCandidate,
        upperCandidate: ConstraintSolutionCandidate,
        isSubtype: ConstraintSolutionSubtype,
        emit: ConstraintSolutionEmit
    ) -> Bool {
        guard rowCount >= 0, let entry = constraintSolutionSelectionEntry
        else { return false }
        let (inputCount, overflow) = rowCount.multipliedReportingOverflow(by: 4)
        guard !overflow, input.count == inputCount else { return false }
        return input.withUnsafeBufferPointer { buffer in
            entry(
                buffer.baseAddress, buffer.count, rowCount, errorType, context,
                lowerCandidate, upperCandidate, isSubtype, emit
            ) == 1
        }
    }
}
