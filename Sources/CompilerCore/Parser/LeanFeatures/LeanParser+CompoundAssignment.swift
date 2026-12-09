extension LeanParser {
    enum CompoundAssignmentLHS: UInt8 {
        case name = 0
        case indexed = 1
        case member = 2
        case safeMember = 3
        case call = 4
        case thisRef = 5
        case nullAssert = 6
        case other = 7
    }

    enum CompoundAssignmentPlan: UInt8 {
        case reject = 0
        case name = 1
        case indexed = 2
        case member = 3
        case safeMember = 4
        case callResult = 5
        case nullAssertedIndexed = 6
    }

    private typealias CompoundAssignmentScan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int
    ) -> UInt64

    private typealias CompoundAssignmentPlanner = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> UInt8

    private static let compoundAssignmentScanEntry = featureSymbol(
        "kswiftk_lean_parser_scan_compound_assignment", as: CompoundAssignmentScan.self
    )

    private static let compoundAssignmentPlanEntry = featureSymbol(
        "kswiftk_lean_parser_plan_compound_assignment", as: CompoundAssignmentPlanner.self
    )

    private static let readCompoundAssignmentToken: ReadToken = { state, offset in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(offset) else { return TokenCode.eof.rawValue }
        return tokenCode(tokens[offset].kind).rawValue
    }

    static func scanCompoundAssignment(
        _ tokens: ArraySlice<Token>,
        diagnostics: DiagnosticEngine?
    ) -> (index: Int, op: CompoundAssignOp)? {
        guard let scan = compoundAssignmentScanEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let encoded = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(UnsafeMutableRawPointer(mutating: state), readCompoundAssignmentToken, buffer.count)
            }
        }
        guard encoded != 0 else { return nil }

        // The low three bits encode the operator tag, followed by the token offset.
        let op: CompoundAssignOp
        switch encoded % 8 {
        case 1: op = .plusAssign
        case 2: op = .minusAssign
        case 3: op = .timesAssign
        case 4: op = .divAssign
        case 5: op = .modAssign
        default:
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard let offset = Int(exactly: encoded / 8), offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return (tokens.startIndex + offset, op)
    }

    static func planCompoundAssignment(
        _ lhs: CompoundAssignmentLHS,
        allowMemberAssign: Bool,
        explicitCall: Bool = false,
        hasTypeArguments: Bool = false,
        hasArguments: Bool = false,
        hasIndexedOperand: Bool = false,
        diagnostics: DiagnosticEngine?,
        at range: SourceRange
    ) -> CompoundAssignmentPlan? {
        guard let plan = compoundAssignmentPlanEntry,
              let result = CompoundAssignmentPlan(rawValue: plan(
                  lhs.rawValue, allowMemberAssign ? 1 : 0, explicitCall ? 1 : 0,
                  hasTypeArguments ? 1 : 0, hasArguments ? 1 : 0, hasIndexedOperand ? 1 : 0
              ))
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return result
    }
}
