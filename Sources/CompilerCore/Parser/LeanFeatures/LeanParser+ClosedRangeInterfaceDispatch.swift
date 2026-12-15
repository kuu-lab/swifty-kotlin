extension LeanParser {
    static func closedRangeInterfaceLinkName(_ input: ClosedRangeInterfaceDispatchInput) -> String? {
        guard let result = runWordBatch([input])?.first else {
            preconditionFailure("Lean closed range interface dispatch is unavailable")
        }
        switch result.dispatch {
        case nil: return nil
        case .floatStart: return "__kk_float_range_start"
        case .floatEnd: return "__kk_float_range_endInclusive"
        case .floatContains: return "__kk_float_range_contains"
        case .floatIsEmpty: return "__kk_float_range_isEmpty"
        case .floatLessThanOrEquals: return "__kk_float_range_lessThanOrEquals"
        case .doubleStart: return "__kk_double_range_start"
        case .doubleEnd: return "__kk_double_range_endInclusive"
        case .doubleContains: return "__kk_double_range_contains"
        case .doubleIsEmpty: return "__kk_double_range_isEmpty"
        case .doubleLessThanOrEquals: return "__kk_double_range_lessThanOrEquals"
        case .rangeContains: return "__kk_range_contains"
        case .rangeIsEmpty: return "__kk_range_isEmpty"
        }
    }
}
