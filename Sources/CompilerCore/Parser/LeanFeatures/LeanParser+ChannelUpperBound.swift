extension LeanParser {
    private enum ChannelBoundQuery: UInt8 {
        case readableCapture = 0
        case inspect = 1
        case declaredBounds = 2
        case matchesNominal = 3
    }

    private enum ChannelBoundNode: UInt32 {
        case nominal = 1
        case intersection = 2
        case parameter = 3
    }

    private struct ChannelBoundContext {
        let types: TypeSystem
        let channel: SymbolID
    }

    private typealias EmitChannelBoundWord = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias QueryChannelBound = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UInt32, UnsafeMutableRawPointer?, EmitChannelBoundWord?
    ) -> UInt32
    private typealias FindChannelUpperBound = @convention(c) (
        UnsafeMutableRawPointer, QueryChannelBound, UInt32
    ) -> UInt64

    private static let findChannelUpperBound = featureSymbol(
        "kswiftk_lean_parser_channel_upper_bound", as: FindChannelUpperBound.self
    )

    private static let queryChannelBound: QueryChannelBound = { state, operation, id, output, emit in
        let context = state.assumingMemoryBound(to: ChannelBoundContext.self).pointee
        let types = context.types
        let rawID = Int32(bitPattern: id)
        switch ChannelBoundQuery(rawValue: operation)! {
        case .readableCapture:
            return UInt32(bitPattern: types.capturedReadableUpperBound(of: TypeID(rawValue: rawID)).rawValue)
        case .inspect:
            let readable = types.makeNonNullable(TypeID(rawValue: rawID))
            let output = output!
            let emit = emit!
            switch types.kind(of: readable) {
            case let .classType(nominal):
                emit(output, ChannelBoundNode.nominal.rawValue)
                emit(output, UInt32(bitPattern: readable.rawValue))
                emit(output, UInt32(bitPattern: nominal.classSymbol.rawValue))
            case let .intersection(parts):
                emit(output, ChannelBoundNode.intersection.rawValue)
                for part in parts {
                    emit(output, UInt32(bitPattern: part.rawValue))
                }
            case let .typeParam(parameter):
                emit(output, ChannelBoundNode.parameter.rawValue)
                emit(output, UInt32(bitPattern: parameter.symbol.rawValue))
                if let capture = parameter.capture {
                    emit(output, UInt32(bitPattern: capture.upper.rawValue))
                }
            default:
                break
            }
        case .declaredBounds:
            let output = output!
            let emit = emit!
            for bound in types.declaredUpperBounds(for: SymbolID(rawValue: rawID)) {
                emit(output, UInt32(bitPattern: bound.rawValue))
            }
        case .matchesNominal:
            return types.isNominalSubtypeSymbol(SymbolID(rawValue: rawID), of: context.channel) ? 1 : 0
        }
        return 0
    }

    static func channelUpperBound(of root: TypeID, channel: SymbolID, types: TypeSystem) -> TypeID? {
        let find = requireLeanResult(findChannelUpperBound)
        var context = ChannelBoundContext(types: types, channel: channel)
        let result = withUnsafeMutablePointer(to: &context) { state in
            find(state, queryChannelBound, UInt32(bitPattern: root.rawValue))
        }
        if result == UInt64(UInt32.max) + 1 { return nil }
        let rawValue = requireLeanResult(UInt32(exactly: result))
        return TypeID(rawValue: Int32(bitPattern: rawValue))
    }
}
