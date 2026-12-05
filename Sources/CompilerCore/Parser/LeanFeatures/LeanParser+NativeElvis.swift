package struct NativeElvisPlan {
    package enum Conversion: UInt8 {
        case identity = 0
        case rawToAggregate = 1
        case aggregateToRaw = 2
    }

    package let lhsConversion: Conversion
    package let rhsConversion: Conversion
    package let selectAggregate: Bool

    private static let binding = NativeElvisScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func authoritative(
        lhsAggregate: Bool,
        rhsAggregate: Bool,
        resultAggregate: Bool
    ) -> NativeElvisPlan {
        let result = requireLeanResult(binding?.call(NativeElvisInput(
            lhsAggregate: lhsAggregate ? 1 : 0,
            rhsAggregate: rhsAggregate ? 1 : 0,
            resultAggregate: resultAggregate ? 1 : 0
        )))
        return NativeElvisPlan(
            lhsConversion: requireLeanResult(Conversion(rawValue: result.lhsConversion)),
            rhsConversion: requireLeanResult(Conversion(rawValue: result.rhsConversion)),
            selectAggregate: result.selectAggregate == 1
        )
    }
}
