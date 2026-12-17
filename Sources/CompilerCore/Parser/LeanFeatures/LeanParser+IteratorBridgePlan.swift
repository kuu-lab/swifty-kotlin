extension LeanParser {
    enum IteratorBridgeCallee: UInt8 {
        case listIterator = 0
        case rangeIterator = 1
        case rangeHasNext = 2
        case iteratorHasNext = 3
        case rangeNext = 4
        case iteratorNext = 5
        case listIteratorMember = 6
        case iteratorMember = 7
    }

    enum IteratorBridgeAction: UInt8 {
        case unchanged = 0
        case copyReceiver = 1
        case listIterator = 2
        case mapIterator = 3
        case ulongRangeIterator = 4
        case uintRangeIterator = 5
        case listHasNext = 6
        case mapHasNext = 7
        case ulongRangeHasNext = 8
        case builderHasNext = 9
        case listNext = 10
        case mapNext = 11
        case ulongRangeNext = 12
        case builderNext = 13
        case iteratorNext = 14
    }

    enum IteratorBridgeKind: UInt8 {
        case none = 0
        case list = 1
        case map = 2
        case ulongRange = 3
        case builder = 4
    }

    enum IteratorBridgeThrownChannel: UInt8 {
        case discard = 0
        case keepSlot = 1
        case preserve = 2
    }

    private static let iteratorBridgePlanBinding = IteratorBridgePlanScalar(resolve: resolveFeatureSymbol)

    static func iteratorBridgePlan(
        _ callee: IteratorBridgeCallee,
        ulongRange: Bool,
        uintType: Bool,
        list: Bool,
        set: Bool,
        map: Bool,
        ulongRangeIterator: Bool,
        listIterator: Bool,
        mapIterator: Bool,
        builder: Bool
    ) -> (action: IteratorBridgeAction, kind: IteratorBridgeKind, thrownChannel: IteratorBridgeThrownChannel)? {
        guard let result = iteratorBridgePlanBinding?.call(IteratorBridgePlanInput(
            callee: callee.rawValue,
            ulongRange: ulongRange ? 1 : 0,
            uintType: uintType ? 1 : 0,
            list: list ? 1 : 0,
            set: set ? 1 : 0,
            map: map ? 1 : 0,
            ulongRangeIterator: ulongRangeIterator ? 1 : 0,
            listIterator: listIterator ? 1 : 0,
            mapIterator: mapIterator ? 1 : 0,
            builder: builder ? 1 : 0
        )), let action = IteratorBridgeAction(rawValue: result.action),
            let kind = IteratorBridgeKind(rawValue: result.resultKind),
            let thrownChannel = IteratorBridgeThrownChannel(rawValue: result.thrownChannel)
        else {
            return nil
        }
        return (action, kind, thrownChannel)
    }
}
