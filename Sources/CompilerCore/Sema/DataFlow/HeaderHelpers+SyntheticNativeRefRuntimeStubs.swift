
extension DataFlowSemaPhase {
    func registerSyntheticNativeRefRuntimeStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let nativeRefPkg = ensurePackage(
            path: ["kotlin", "native", "ref"],
            symbols: symbols,
            interner: interner
        )
        let nativeRuntimePkg = ensurePackage(
            path: ["kotlin", "native", "runtime"],
            symbols: symbols,
            interner: interner
        )

        let experimentalNativeApiSymbol = lookupOrRegisterExperimentalNativeApiAnnotation(
            symbols: symbols,
            interner: interner
        )
        let nativeRuntimeApiSymbol = symbols.lookup(
            fqName: nativeRuntimePkg + [interner.intern("NativeRuntimeApi")]
        )

        ensureExperimentalNativeApiRequiresOptIn(
            markerSymbol: experimentalNativeApiSymbol,
            symbols: symbols
        )

        registerRootSetStatisticsStub(
            packageFQName: nativeRuntimePkg,
            nativeRuntimeApiSymbol: nativeRuntimeApiSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerSweepStatisticsStub(
            packageFQName: nativeRuntimePkg,
            nativeRuntimeApiSymbol: nativeRuntimeApiSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerGCInfoStub(
            packageFQName: nativeRuntimePkg,
            nativeRuntimeApiSymbol: nativeRuntimeApiSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

    }

    private func registerRootSetStatisticsStub(
        packageFQName: [InternedString],
        nativeRuntimeApiSymbol: SymbolID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let classSymbol = ensureNativeRuntimeClassStub(
            named: "RootSetStatistics",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )
        attachNativeRuntimeApi(
            to: classSymbol,
            markerFQName: nativeRuntimeApiSymbol.flatMap {
                symbols.symbol($0)?.fqName.map { interner.resolve($0) }.joined(separator: ".")
            } ?? "kotlin.native.runtime.NativeRuntimeApi",
            symbols: symbols
        )
    }

    private func registerSweepStatisticsStub(
        packageFQName: [InternedString],
        nativeRuntimeApiSymbol: SymbolID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let classSymbol = ensureNativeRuntimeClassStub(
            named: "SweepStatistics",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )
        attachNativeRuntimeApi(
            to: classSymbol,
            markerFQName: nativeRuntimeApiSymbol.flatMap {
                symbols.symbol($0)?.fqName.map { interner.resolve($0) }.joined(separator: ".")
            } ?? "kotlin.native.runtime.NativeRuntimeApi",
            symbols: symbols
        )

    }

    private func registerGCInfoStub(
        packageFQName: [InternedString],
        nativeRuntimeApiSymbol: SymbolID?,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let gcInfoSymbol = ensureNativeRuntimeClassStub(
            named: "GCInfo",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )
        _ = ensureNativeRuntimeClassStub(
            named: "RootSetStatistics",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )
        _ = ensureNativeRuntimeClassStub(
            named: "SweepStatistics",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )
        let memoryUsageSymbol = ensureNativeRuntimeClassStub(
            named: "MemoryUsage",
            packageFQName: packageFQName,
            symbols: symbols,
            types: types,
            interner: interner
        )

        let nativeRuntimeApiFQName = nativeRuntimeApiSymbol.flatMap {
            symbols.symbol($0)?.fqName.map { interner.resolve($0) }.joined(separator: ".")
        } ?? "kotlin.native.runtime.NativeRuntimeApi"
        attachNativeRuntimeApi(
            to: gcInfoSymbol,
            markerFQName: nativeRuntimeApiFQName,
            symbols: symbols
        )
        attachNativeRuntimeApi(
            to: memoryUsageSymbol,
            markerFQName: nativeRuntimeApiFQName,
            symbols: symbols
        )

    }

    private func ensureExperimentalNativeApiRequiresOptIn(
        markerSymbol: SymbolID?,
        symbols: SymbolTable
    ) {
        guard let markerSymbol else {
            return
        }
        let requiresOptInRecord = MetadataAnnotationRecord(
            annotationFQName: "kotlin.RequiresOptIn"
        )
        if symbols.deferUntilAfterImportedShellMaterializes(markerSymbol, work: { [self] in
            ensureExperimentalNativeApiRequiresOptIn(markerSymbol: markerSymbol, symbols: symbols)
        }) {
            return
        }
        var annotations = symbols.annotations(for: markerSymbol)
        guard !annotations.contains(where: { $0.annotationFQName == requiresOptInRecord.annotationFQName }) else {
            return
        }
        annotations.append(requiresOptInRecord)
        symbols.setAnnotations(annotations, for: markerSymbol)
    }

    private func lookupOrRegisterExperimentalNativeApiAnnotation(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        let fqName = ["kotlin", "experimental", "ExperimentalNativeApi"]
            .map { interner.intern($0) }
        return symbols.lookup(fqName: fqName)
    }

    private func attachExperimentalNativeApi(
        to symbol: SymbolID,
        markerFQName: String,
        symbols: SymbolTable
    ) {
        let record = MetadataAnnotationRecord(
            annotationFQName: markerFQName.isEmpty
                ? "kotlin.experimental.ExperimentalNativeApi"
                : markerFQName
        )
        if symbols.deferUntilAfterImportedShellMaterializes(symbol, work: { [self] in
            attachExperimentalNativeApi(to: symbol, markerFQName: markerFQName, symbols: symbols)
        }) {
            return
        }
        var annotations = symbols.annotations(for: symbol)
        guard !annotations.contains(record) else {
            return
        }
        annotations.append(record)
        symbols.setAnnotations(annotations, for: symbol)
    }

    private func attachNativeRuntimeApi(
        to symbol: SymbolID,
        markerFQName: String,
        symbols: SymbolTable
    ) {
        let record = MetadataAnnotationRecord(
            annotationFQName: markerFQName.isEmpty
                ? "kotlin.native.runtime.NativeRuntimeApi"
                : markerFQName
        )
        if symbols.deferUntilAfterImportedShellMaterializes(symbol, work: { [self] in
            attachNativeRuntimeApi(to: symbol, markerFQName: markerFQName, symbols: symbols)
        }) {
            return
        }
        var annotations = symbols.annotations(for: symbol)
        guard !annotations.contains(record) else {
            return
        }
        annotations.append(record)
        symbols.setAnnotations(annotations, for: symbol)
    }

    private func ensureNativeRuntimeClassStub(
        named name: String,
        packageFQName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> SymbolID {
        let className = interner.intern(name)
        let classFQName = packageFQName + [className]
        let classSymbol: SymbolID
        if let existing = symbols.lookup(fqName: classFQName) {
            classSymbol = existing
        } else {
            classSymbol = symbols.define(
                kind: .class,
                name: className,
                fqName: classFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        if let pkgSymbol = symbols.lookup(fqName: packageFQName) {
            symbols.setParentSymbol(pkgSymbol, for: classSymbol)
        }
        symbols.setPropertyType(nominalType(classSymbol, types: types), for: classSymbol)
        return classSymbol
    }
}
