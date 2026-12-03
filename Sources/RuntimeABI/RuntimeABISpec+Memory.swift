private let abi = RuntimeABISectionBuilder("Memory")

public extension RuntimeABISpec {
    static let gcCollectSpec: RuntimeABIFunctionSpec = abi.nt("kk_gc_collect", "gcRaw", ret: .void)

    static let memoryFunctions: [RuntimeABIFunctionSpec] = [
        gcCollectSpec,
    ]
}
