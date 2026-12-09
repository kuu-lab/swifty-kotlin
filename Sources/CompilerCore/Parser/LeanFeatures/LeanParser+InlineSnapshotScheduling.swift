extension LeanParser {
    typealias InlineSnapshotDependency = (symbol: SymbolID, isBodylessCall: Bool)

    private typealias AppendSnapshotDependency = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Void
    private typealias ScanSnapshotDependencies = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer, AppendSnapshotDependency
    ) -> Void
    private typealias EmitInlineSnapshot = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias ScheduleInlineSnapshots = @convention(c) (
        UnsafePointer<UInt32>?, Int, UnsafeMutableRawPointer, ScanSnapshotDependencies, EmitInlineSnapshot
    ) -> UInt8

    private static let inlineSnapshotScheduleEntry = featureSymbol(
        "kswiftk_lean_parser_inline_snapshot_schedule", as: ScheduleInlineSnapshots.self
    )

    private final class InlineSnapshotScheduleState {
        let dependencies: (SymbolID) -> [InlineSnapshotDependency]
        var order: [SymbolID] = []

        init(dependencies: @escaping (SymbolID) -> [InlineSnapshotDependency]) {
            self.dependencies = dependencies
        }
    }

    static func inlineSnapshotSchedule(
        roots: [SymbolID],
        dependencies: @escaping (SymbolID) -> [InlineSnapshotDependency]
    ) -> [SymbolID]? {
        guard let schedule = inlineSnapshotScheduleEntry else { return nil }
        let state = InlineSnapshotScheduleState(dependencies: dependencies)
        let status = roots.map { UInt32(bitPattern: $0.rawValue) }.withUnsafeBufferPointer { input in
            schedule(
                input.baseAddress, input.count, Unmanaged.passUnretained(state).toOpaque(),
                { opaque, symbol, output, append in
                    let state = Unmanaged<InlineSnapshotScheduleState>.fromOpaque(opaque).takeUnretainedValue()
                    for dependency in state.dependencies(SymbolID(rawValue: Int32(bitPattern: symbol))) {
                        append(output, UInt32(bitPattern: dependency.symbol.rawValue), dependency.isBodylessCall ? 1 : 0)
                    }
                },
                { opaque, symbol in
                    let state = Unmanaged<InlineSnapshotScheduleState>.fromOpaque(opaque).takeUnretainedValue()
                    state.order.append(SymbolID(rawValue: Int32(bitPattern: symbol)))
                }
            )
        }
        return status == 1 ? state.order : nil
    }
}
