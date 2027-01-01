extension DataFlowSemaPhase {
    func initializeSourceBackedCloseableTypes(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        jvmSourceManager: SourceManager?
    ) {
        func realInterface(_ fqName: [InternedString]) -> SymbolID? {
            symbols.lookupAll(fqName: fqName).first {
                guard let symbol = symbols.symbol($0), symbol.kind == .interface else { return false }
                return !symbol.flags.contains(.synthetic) || symbol.flags.contains(.importedLibrary)
            }
        }

        func mergeSupertypes(_ added: [SymbolID], into symbol: SymbolID, onlyIfChanged: Bool = false) {
            var parents = symbols.directSupertypes(for: symbol)
            let originalCount = parents.count
            for parent in added where !parents.contains(parent) {
                parents.append(parent)
            }
            if onlyIfChanged, parents.count == originalCount { return }
            parents.sort { $0.rawValue < $1.rawValue }
            symbols.setDirectSupertypes(parents, for: symbol)
            types.setNominalDirectSupertypes(parents, for: symbol)
        }

        let javaIOCloseableFQName = ["java", "io", "Closeable"].map(interner.intern)
        let javaLangAutoCloseableFQName = ["java", "lang", "AutoCloseable"].map(interner.intern)
        // The JVM often keeps a bootstrap Closeable interface for its I/O
        // declarations. Preserve the JDK superinterface even when Kotlin's
        // AutoCloseable is a typealias rather than a separate native owner.
        if let jvmSourceManager,
           let closeable = symbols.lookup(fqName: javaIOCloseableFQName),
           symbols.symbol(closeable)?.flags.contains(.synthetic) == true,
           let autoCloseable = symbols.lookup(fqName: javaLangAutoCloseableFQName),
           let site = symbols.symbol(autoCloseable)?.declSite,
           jvmSourceManager.origin(of: site.start.file) == .residualStdlib
        {
            mergeSupertypes([autoCloseable], into: closeable, onlyIfChanged: true)
        }

        let kotlinPackage = [interner.intern("kotlin")]
        let autoCloseableFQName = kotlinPackage + [interner.intern("AutoCloseable")]
        let ioCloseableFQName = kotlinPackage + [
            interner.intern("io"),
            interner.intern("Closeable"),
        ]

        let autoCloseableSymbol = realInterface(autoCloseableFQName)
        if let autoCloseableSymbol {
            types.closeableInterfaceSymbol = autoCloseableSymbol
            types.closeableTypeID = types.make(.classType(ClassType(
                classSymbol: autoCloseableSymbol,
                args: [],
                nullability: .nonNull
            )))
        }

        guard let ioCloseableSymbol = realInterface(ioCloseableFQName), let autoCloseableSymbol else { return }
        types.ioCloseableInterfaceSymbol = ioCloseableSymbol

        guard let javaIOCloseableSymbol = symbols.lookup(fqName: javaIOCloseableFQName) else {
            return
        }

        var closeableParents = [ioCloseableSymbol]
        if let javaAutoCloseable = symbols.lookup(fqName: javaLangAutoCloseableFQName) {
            mergeSupertypes([autoCloseableSymbol], into: javaAutoCloseable, onlyIfChanged: true)
            closeableParents.append(javaAutoCloseable)
        }
        mergeSupertypes(closeableParents, into: javaIOCloseableSymbol)

        let syntheticJavaIOCloseableTypes = [
            "Reader", "BufferedReader", "Writer", "BufferedWriter",
            "InputStream", "OutputStream",
        ]
        for name in syntheticJavaIOCloseableTypes {
            let fqName = [
                interner.intern("java"),
                interner.intern("io"),
                interner.intern(name),
            ]
            guard let symbol = symbols.lookup(fqName: fqName),
                  let info = symbols.symbol(symbol),
                  info.flags.contains(.synthetic)
            else {
                continue
            }
            mergeSupertypes([ioCloseableSymbol, javaIOCloseableSymbol], into: symbol)
        }
    }
}
