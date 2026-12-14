enum FlowBuilderElementPlan: Equatable {
    case noEvidence
    case fixed(TypeID)
    case joinEmissions
}

extension LeanParser {
    private static let flowBuilderReceiver = FlowBuilderReceiverScalar(resolve: resolveFeatureSymbol)
    private static let flowBuilderElement = FlowBuilderElementScalar(resolve: resolveFeatureSymbol)

    static func shouldLookupFlowBuilderEmit(
        hasSession: Bool,
        hasReceiver: Bool,
        currentThis: SymbolID?,
        outerThis: SymbolID?
    ) -> Bool {
        let result = requireLeanResult(flowBuilderReceiver?.call(FlowBuilderReceiverInput(
            hasSession: hasSession ? 1 : 0,
            hasReceiver: hasReceiver ? 1 : 0,
            currentThis: currentThis.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0,
            outerThis: outerThis.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
        )))
        return result.lookupEmit != 0
    }

    static func flowBuilderElementPlan(
        preferred: TypeID?,
        projection: TypeArg?,
        hasEmissions: Bool
    ) -> FlowBuilderElementPlan {
        let projectionKind: UInt8
        let projectedType: TypeID
        switch projection {
        case let .invariant(type): (projectionKind, projectedType) = (1, type)
        case let .in(type): (projectionKind, projectedType) = (2, type)
        case let .out(type): (projectionKind, projectedType) = (3, type)
        case .star: (projectionKind, projectedType) = (4, .invalid)
        case nil: (projectionKind, projectedType) = (0, .invalid)
        }
        let result = requireLeanResult(flowBuilderElement?.call(FlowBuilderElementInput(
            hasPreferred: preferred == nil ? 0 : 1,
            preferredType: UInt32(bitPattern: (preferred ?? .invalid).rawValue),
            projectionKind: projectionKind,
            projectedType: UInt32(bitPattern: projectedType.rawValue),
            hasEmissions: hasEmissions ? 1 : 0
        )))
        switch result.tag {
        case 0: return .noEvidence
        case 1: return .fixed(TypeID(rawValue: Int32(bitPattern: result.type)))
        case 2: return .joinEmissions
        default: return requireLeanResult(nil)
        }
    }
}
