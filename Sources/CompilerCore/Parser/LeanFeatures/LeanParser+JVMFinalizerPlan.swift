extension LeanParser {
    private static let jvmExitedFinalizerIndicesEntry = featureSymbol(
        "kswiftk_lean_batch_jvm_exited_finalizer_indices", as: LeanBatchCall.EntryPoint.self
    )
    private static let jvmLiveFinalizerRegionsEntry = featureSymbol(
        "kswiftk_lean_batch_jvm_live_finalizer_regions", as: LeanBatchCall.EntryPoint.self
    )

    static func jvmExitedFinalizerIndices(loopDepths: [Int], leavingLoop: Int?, leavingInline: Int?) -> [Int] {
        let input = [leavingLoop.map(UInt64.init) ?? .max, leavingInline.map(UInt64.init) ?? .max]
            + loopDepths.map(UInt64.init)
        return requireLeanResult(try? LeanBatchCall.invoke(
            jvmExitedFinalizerIndicesEntry, input: input, outputCapacity: loopDepths.count
        ).get()).map(Int.init)
    }

    static func jvmLiveFinalizerRegions(regionDepth: Int, activeStarts: [Bool]) -> [Int] {
        let input = [UInt64(regionDepth)] + activeStarts.map { $0 ? 1 : 0 }
        return requireLeanResult(try? LeanBatchCall.invoke(
            jvmLiveFinalizerRegionsEntry, input: input, outputCapacity: activeStarts.count
        ).get()).map(Int.init)
    }
}
