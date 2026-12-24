
extension DataFlowSemaPhase {
    func registerSyntheticExperimentalMarkerStubs(
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let kotlinPkg = ensurePackage(
            path: ["kotlin"],
            symbols: symbols,
            interner: interner
        )
        let kotlinPkgSymbol = symbols.lookup(fqName: kotlinPkg) ?? .invalid

        // The annotation's contract is a normal Kotlin declaration. Keep the
        // synthetic form only when compiling without that declaration.
        if !BundledSyntheticStubRegistration.bundledIndex.containsNominal(
            fqName: kotlinPkg + [interner.intern("ExperimentalVersionOverloading")]
        ) {
            registerVersionOverloadingBootstrap(
                packageFQName: kotlinPkg,
                packageSymbol: kotlinPkgSymbol,
                symbols: symbols,
                interner: interner
            )
        }
    }

    private func registerVersionOverloadingBootstrap(
        packageFQName: [InternedString],
        packageSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let className = interner.intern("ExperimentalVersionOverloading")
        let classFQName = packageFQName + [className]

        let classSymbol: SymbolID
        if let existing = symbols.lookup(fqName: classFQName) {
            classSymbol = existing
        } else {
            classSymbol = symbols.define(
                kind: .annotationClass,
                name: className,
                fqName: classFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        if packageSymbol != .invalid {
            symbols.setParentSymbol(packageSymbol, for: classSymbol)
        }

        if symbols.deferUntilAfterImportedShellMaterializes(classSymbol, work: { [self] in
            registerVersionOverloadingBootstrap(
                packageFQName: packageFQName,
                packageSymbol: packageSymbol,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        // Exactly the annotations declared by ExperimentalVersionOverloading.kt.
        // The bare bootstrap still supports IntroducedAt without bundled sources.
        let records = [
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.RequiresOptIn",
                arguments: ["level=RequiresOptIn.Level.ERROR"]
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Target",
                arguments: ["AnnotationTarget.ANNOTATION_CLASS"]
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Retention",
                arguments: ["AnnotationRetention.BINARY"]
            ),
        ]
        var annotations = symbols.annotations(for: classSymbol)
        for record in records where !annotations.contains(record) {
            annotations.append(record)
        }
        symbols.setAnnotations(annotations, for: classSymbol)
    }
}
