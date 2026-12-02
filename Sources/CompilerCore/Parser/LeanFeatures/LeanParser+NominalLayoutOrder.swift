import Foundation

extension LeanParser {
    private static let nominalLayoutOrderEntry = featureSymbol("kswiftk_lean_parser_nominal_layout_order", as: ComputeNominalLayoutOrder.self)

    private typealias LoadNominalParents = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Int
    private typealias ReadNominalParent = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitNominalLayout = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias ComputeNominalLayoutOrder = @convention(c) (
        UnsafePointer<UInt32>, Int, UInt64, UInt64, UnsafeMutableRawPointer,
        LoadNominalParents, ReadNominalParent, EmitNominalLayout
    ) -> Int32

    enum NominalLayoutIssue: UInt8 {
        case cycle = 1
        case depth = 2
        case count = 3
    }

    private final class NominalLayoutIO {
        let parents: (SymbolID) -> [SymbolID]
        let report: (NominalLayoutIssue, SymbolID) -> Void
        var currentParents: [SymbolID] = []
        var order: [SymbolID] = []

        init(
            parents: @escaping (SymbolID) -> [SymbolID],
            report: @escaping (NominalLayoutIssue, SymbolID) -> Void
        ) {
            self.parents = parents
            self.report = report
        }
    }

    static func nominalLayoutOrder(
        roots: [SymbolID], maxDepth: Int, maxTypes: Int,
        parents: @escaping (SymbolID) -> [SymbolID],
        report: @escaping (NominalLayoutIssue, SymbolID) -> Void
    ) -> [SymbolID]? {
        guard !roots.isEmpty else { return [] }
        guard let nominalLayoutOrder = nominalLayoutOrderEntry else { return nil }
        let io = NominalLayoutIO(parents: parents, report: report)
        let rootIDs = roots.map { UInt32(bitPattern: $0.rawValue) }
        let success = withExtendedLifetime(io) {
            rootIDs.withUnsafeBufferPointer { rootBuffer in
                nominalLayoutOrder(
                    rootBuffer.baseAddress!, rootBuffer.count, UInt64(clamping: maxDepth),
                    UInt64(clamping: maxTypes), Unmanaged.passUnretained(io).toOpaque(),
                    { context, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        io.currentParents = io.parents(SymbolID(rawValue: Int32(bitPattern: node)))
                        return io.currentParents.count
                    },
                    { context, index in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        return UInt32(bitPattern: io.currentParents[index].rawValue)
                    },
                    { context, code, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        let symbol = SymbolID(rawValue: Int32(bitPattern: node))
                        if let issue = NominalLayoutIssue(rawValue: code) {
                            io.report(issue, symbol)
                        } else {
                            io.order.append(symbol)
                        }
                    }
                )
            }
        }
        return success == 1 ? io.order : nil
    }
}
