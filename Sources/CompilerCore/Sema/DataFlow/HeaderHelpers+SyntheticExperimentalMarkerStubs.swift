
extension DataFlowSemaPhase {
    func registerSyntheticExperimentalMarkerStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinPkg = ensurePackage(
            path: ["kotlin"],
            symbols: symbols,
            interner: interner
        )
        let kotlinPkgSymbol = symbols.lookup(fqName: kotlinPkg) ?? .invalid

        let versionOverloading = interner.intern("ExperimentalVersionOverloading")
        // The annotation's contract is a normal Kotlin declaration. Keep the
        // synthetic form only when compiling without that declaration.
        if !BundledSyntheticStubRegistration.bundledIndex.containsNominal(fqName: kotlinPkg + [versionOverloading]) {
            registerSyntheticExperimentalMarker(
                named: "ExperimentalVersionOverloading",
                packageFQName: kotlinPkg,
                packageSymbol: kotlinPkgSymbol,
                severity: "ERROR",
                symbols: symbols,
                interner: interner
            )
        }

        let kotlinExperimentalPkg = ensurePackage(
            path: ["kotlin", "experimental"],
            symbols: symbols,
            interner: interner
        )
        let kotlinExperimentalPkgSymbol = symbols.lookup(fqName: kotlinExperimentalPkg) ?? .invalid
        if !BundledSyntheticStubRegistration.bundledIndex.containsNominal(
            fqName: kotlinExperimentalPkg + [interner.intern("ExpectRefinement")]
        ) {
            registerSyntheticExpectRefinementAnnotation(
                packageFQName: kotlinExperimentalPkg,
                packageSymbol: kotlinExperimentalPkgSymbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }
    }

    private func registerSyntheticExperimentalMarker(
        named name: String,
        packageFQName: [InternedString],
        packageSymbol: SymbolID,
        severity: String,
        message: String? = nil,
        targetArguments: [String]? = ["AnnotationTarget.ANNOTATION_CLASS"],
        retentionArgument: String? = "AnnotationRetention.BINARY",
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let className = interner.intern(name)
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

        var requiresOptInArguments = ["level=RequiresOptIn.Level.\(severity)"]
        if let message {
            requiresOptInArguments.insert("message=\(message)", at: 0)
        }
        let requiresOptInRecord = MetadataAnnotationRecord(
            annotationFQName: "kotlin.RequiresOptIn",
            arguments: requiresOptInArguments
        )
        if symbols.deferUntilAfterImportedShellMaterializes(classSymbol, work: { [self] in
            registerSyntheticExperimentalMarker(
                named: name,
                packageFQName: packageFQName,
                packageSymbol: packageSymbol,
                severity: severity,
                message: message,
                targetArguments: targetArguments,
                retentionArgument: retentionArgument,
                symbols: symbols,
                interner: interner
            )
        }) {
            return
        }
        var annotations = symbols.annotations(for: classSymbol)
        if !annotations.contains(requiresOptInRecord) {
            annotations.append(requiresOptInRecord)
        }
        if let targetArguments {
            let targetRecord = MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Target",
                arguments: targetArguments
            )
            if !annotations.contains(targetRecord) {
                annotations.append(targetRecord)
            }
        }
        if let retentionArgument {
            let retentionRecord = MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Retention",
                arguments: [retentionArgument]
            )
            if !annotations.contains(retentionRecord) {
                annotations.append(retentionRecord)
            }
        }
        symbols.setAnnotations(annotations, for: classSymbol)
    }

    private func registerSyntheticExpectRefinementAnnotation(
        packageFQName: [InternedString],
        packageSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let className = interner.intern("ExpectRefinement")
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
            registerSyntheticExpectRefinementAnnotation(
                packageFQName: packageFQName,
                packageSymbol: packageSymbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }) {
            return
        }

        let metadata = [
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Target",
                arguments: ["AnnotationTarget.CLASS"]
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.annotation.Retention",
                arguments: ["AnnotationRetention.SOURCE"]
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.SinceKotlin",
                arguments: ["\"2.2\""]
            ),
            MetadataAnnotationRecord(annotationFQName: "kotlin.ExperimentalMultiplatform"),
        ]

        var annotations = symbols.annotations(for: classSymbol)
        var didAppend = false
        for record in metadata where !annotations.contains(record) {
            annotations.append(record)
            didAppend = true
        }
        if didAppend {
            symbols.setAnnotations(annotations, for: classSymbol)
        }

        let ownerType = types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [],
            nullability: .nonNull
        )))
        let initName = interner.intern("<init>")
        let initFQName = classFQName + [initName]
        let hasImplicitConstructor = symbols.lookupAll(fqName: initFQName).contains { symbolID in
            guard symbols.symbol(symbolID)?.kind == .constructor,
                  let signature = symbols.functionSignature(for: symbolID)
            else {
                return false
            }
            return signature.parameterTypes.isEmpty && signature.returnType == ownerType
        }
        guard !hasImplicitConstructor else {
            return
        }

        let constructorSymbol = symbols.define(
            kind: .constructor,
            name: initName,
            fqName: initFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(classSymbol, for: constructorSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: ownerType,
                valueParameterSymbols: [],
                valueParameterHasDefaultValues: [],
                valueParameterIsVararg: []
            ),
            for: constructorSymbol
        )
    }
}
