extension LeanParser {
    static func closedRangeInterfaceLinkName(_ input: ClosedRangeInterfaceDispatchInput) -> String? {
        guard let result = runWordBatch([input])?.first else {
            preconditionFailure("Lean closed range interface dispatch is unavailable")
        }
        switch result.dispatch {
        case 0: return nil
        case 1: return "__kk_float_range_start"
        case 2: return "__kk_float_range_endInclusive"
        case 3: return "__kk_float_range_contains"
        case 4: return "__kk_float_range_isEmpty"
        case 5: return "__kk_float_range_lessThanOrEquals"
        case 6: return "__kk_double_range_start"
        case 7: return "__kk_double_range_endInclusive"
        case 8: return "__kk_double_range_contains"
        case 9: return "__kk_double_range_isEmpty"
        case 10: return "__kk_double_range_lessThanOrEquals"
        case 11: return "__kk_range_contains"
        case 12: return "__kk_range_isEmpty"
        default: preconditionFailure("Invalid Lean closed range interface dispatch: \(result.dispatch)")
        }
    }
}
