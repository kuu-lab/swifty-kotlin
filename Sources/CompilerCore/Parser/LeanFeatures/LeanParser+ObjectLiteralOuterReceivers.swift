struct ObjectLiteralOuterReceivers {
    var outerClasses: [SymbolID] = []
    var properties: Set<SymbolID> = []
    var mutableProperties: Set<SymbolID> = []
}

extension LeanParser {
    private typealias ReadOuterReceiverGraph = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias EmitOuterReceiverCapture = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias ComputeOuterReceivers = @convention(c) (
        UInt64, UInt64, UnsafeMutableRawPointer, ReadOuterReceiverGraph, EmitOuterReceiverCapture
    ) -> Int32

    private static let objectLiteralOuterReceiversEntry = featureSymbol(
        "kswiftk_lean_parser_object_literal_outer_receivers", as: ComputeOuterReceivers.self
    )

    private final class OuterReceiverGraph {
        enum Query: UInt8 {
            case facts = 0
            case parent = 1
            case loadSupertypes = 2
            case loadRegisteredChildren = 3
            case rowElement = 4
        }

        enum Capture: UInt8 {
            case outerClass = 0
            case immutableProperty = 1
            case mutableProperty = 2
        }

        let symbols: SymbolTable
        var row: [SymbolID] = []
        var result = ObjectLiteralOuterReceivers()

        init(symbols: SymbolTable) {
            self.symbols = symbols
        }

        func read(_ query: Query, value: UInt32) -> UInt64 {
            let symbol = SymbolID(rawValue: Int32(bitPattern: value))
            switch query {
            case .facts:
                guard let info = symbols.symbol(symbol) else { return 0 }
                var flags: UInt64 = 0
                if info.kind == .class { flags |= 1 }
                if info.flags.contains(.innerClass) { flags |= 2 }
                if info.kind == .property { flags |= 4 }
                if info.flags.contains(.mutable) { flags |= 8 }
                return flags
            case .parent:
                return Self.encode(symbols.parentSymbol(for: symbol))
            case .loadSupertypes:
                row = symbols.directSupertypes(for: symbol)
                return UInt64(row.count)
            case .loadRegisteredChildren:
                row = Array(symbols.registeredChildren(of: symbol))
                return UInt64(row.count)
            case .rowElement:
                return Self.encode(row[Int(value)])
            }
        }

        func emit(_ kind: Capture, symbol: SymbolID) {
            switch kind {
            case .outerClass:
                result.outerClasses.append(symbol)
            case .immutableProperty:
                result.properties.insert(symbol)
            case .mutableProperty:
                result.properties.insert(symbol)
                result.mutableProperties.insert(symbol)
            }
        }

        static func encode(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
        }
    }

    static func objectLiteralOuterReceivers(
        enclosing: SymbolID?, implicit: SymbolID?, symbols: SymbolTable
    ) -> ObjectLiteralOuterReceivers? {
        guard let compute = objectLiteralOuterReceiversEntry else { return nil }
        let graph = OuterReceiverGraph(symbols: symbols)
        let success = withExtendedLifetime(graph) {
            compute(
                OuterReceiverGraph.encode(enclosing), OuterReceiverGraph.encode(implicit),
                Unmanaged.passUnretained(graph).toOpaque(),
                { context, query, value in
                    let graph = Unmanaged<OuterReceiverGraph>.fromOpaque(context).takeUnretainedValue()
                    return graph.read(OuterReceiverGraph.Query(rawValue: query)!, value: value)
                },
                { context, kind, value in
                    let graph = Unmanaged<OuterReceiverGraph>.fromOpaque(context).takeUnretainedValue()
                    graph.emit(OuterReceiverGraph.Capture(rawValue: kind)!, symbol: SymbolID(rawValue: Int32(bitPattern: value)))
                }
            )
        }
        return success == 1 ? graph.result : nil
    }
}
