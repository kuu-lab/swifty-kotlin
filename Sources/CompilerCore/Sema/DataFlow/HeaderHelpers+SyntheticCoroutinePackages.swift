extension DataFlowSemaPhase {
    func registerCoroutinePackageTree(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let interner = context.interner

        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        if symbols.lookup(fqName: kotlinPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("kotlin"),
                fqName: kotlinPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        // Build the synthetic package tree explicitly so the coroutine stubs
        // stay stable across incremental rebuilds.
        let kotlinCoroutinesPkg = ensureSyntheticCoroutinePackage(
            kotlinPkg + [interner.intern("coroutines")],
            symbols: symbols,
            interner: interner
        )
        let kotlinCoroutinesIntrinsicsPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("intrinsics")],
            symbols: symbols,
            interner: interner
        )
        let cancellationPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("cancellation")],
            symbols: symbols,
            interner: interner
        )
        let kotlinxPkg = ensureSyntheticCoroutinePackage(
            [interner.intern("kotlinx")],
            symbols: symbols,
            interner: interner
        )
        let coroutinesPkg = ensureSyntheticCoroutinePackage(
            kotlinxPkg + [interner.intern("coroutines")],
            symbols: symbols,
            interner: interner
        )
        let kotlinCoroutinesCancellationPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("cancellation")],
            symbols: symbols,
            interner: interner
        )

        context.kotlinPkg = kotlinPkg
        context.kotlinCoroutinesPkg = kotlinCoroutinesPkg
        context.kotlinCoroutinesIntrinsicsPkg = kotlinCoroutinesIntrinsicsPkg
        context.cancellationPkg = cancellationPkg
        context.coroutinesPkg = coroutinesPkg
        context.kotlinCoroutinesCancellationPkg = kotlinCoroutinesCancellationPkg
    }

    func registerChannelAndFlowPackages(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let interner = context.interner
        let coroutinesPkg = context.coroutinesPkg

        let channelsPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("channels")],
            symbols: symbols,
            interner: interner
        )
        let flowPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("flow")],
            symbols: symbols,
            interner: interner
        )

        context.channelsPkg = channelsPkg
        context.flowPkg = flowPkg
    }
}
