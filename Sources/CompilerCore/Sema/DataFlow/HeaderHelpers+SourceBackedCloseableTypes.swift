extension DataFlowSemaPhase {
    func initializeSourceBackedCloseableTypes(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        jvmSourceManager: SourceManager?
    ) {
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
            var parents = symbols.directSupertypes(for: closeable)
            if !parents.contains(autoCloseable) {
                parents.append(autoCloseable)
                parents.sort(by: { $0.rawValue < $1.rawValue })
                symbols.setDirectSupertypes(parents, for: closeable)
                types.setNominalDirectSupertypes(parents, for: closeable)
            }
        }

        let kotlinPackage = [interner.intern("kotlin")]
        let autoCloseableFQName = kotlinPackage + [interner.intern("AutoCloseable")]
        let ioCloseableFQName = kotlinPackage + [
            interner.intern("io"),
            interner.intern("Closeable"),
        ]

        let autoCloseableSymbol = symbols.lookupAll(fqName: autoCloseableFQName).first {
            guard let symbol = symbols.symbol($0), symbol.kind == .interface else {
                return false
            }
            return !symbol.flags.contains(.synthetic) || symbol.flags.contains(.importedLibrary)
        }
        if let autoCloseableSymbol {
            types.closeableInterfaceSymbol = autoCloseableSymbol
            types.closeableTypeID = types.make(.classType(ClassType(
                classSymbol: autoCloseableSymbol,
                args: [],
                nullability: .nonNull
            )))
        }

        guard let ioCloseableSymbol = symbols.lookupAll(fqName: ioCloseableFQName).first(where: {
            guard let symbol = symbols.symbol($0), symbol.kind == .interface else {
                return false
            }
            return !symbol.flags.contains(.synthetic) || symbol.flags.contains(.importedLibrary)
        }) else {
            return
        }
        guard let autoCloseableSymbol else {
            return
        }
        types.ioCloseableInterfaceSymbol = ioCloseableSymbol

        guard let javaIOCloseableSymbol = symbols.lookup(fqName: javaIOCloseableFQName) else {
            return
        }

        if let javaLangAutoCloseableSymbol = symbols.lookup(fqName: javaLangAutoCloseableFQName) {
            var javaLangSupertypes = symbols.directSupertypes(for: javaLangAutoCloseableSymbol)
            if !javaLangSupertypes.contains(autoCloseableSymbol) {
                javaLangSupertypes.append(autoCloseableSymbol)
                javaLangSupertypes.sort(by: { $0.rawValue < $1.rawValue })
                symbols.setDirectSupertypes(javaLangSupertypes, for: javaLangAutoCloseableSymbol)
                types.setNominalDirectSupertypes(javaLangSupertypes, for: javaLangAutoCloseableSymbol)
            }
        }

        var javaSupertypes = symbols.directSupertypes(for: javaIOCloseableSymbol)
        if !javaSupertypes.contains(ioCloseableSymbol) {
            javaSupertypes.append(ioCloseableSymbol)
        }
        if let javaLangAutoCloseableSymbol = symbols.lookup(fqName: javaLangAutoCloseableFQName),
           !javaSupertypes.contains(javaLangAutoCloseableSymbol)
        {
            javaSupertypes.append(javaLangAutoCloseableSymbol)
        }
        javaSupertypes.sort(by: { $0.rawValue < $1.rawValue })
        symbols.setDirectSupertypes(javaSupertypes, for: javaIOCloseableSymbol)
        types.setNominalDirectSupertypes(javaSupertypes, for: javaIOCloseableSymbol)

        let syntheticJavaIOCloseableTypes = [
            "Reader", "BufferedReader", "Writer", "BufferedWriter",
            "InputStream", "OutputStream",
        ]
        let javaCloseableSupertypes = [javaIOCloseableSymbol]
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
            var supertypes = symbols.directSupertypes(for: symbol)
            if !supertypes.contains(ioCloseableSymbol) {
                supertypes.append(ioCloseableSymbol)
            }
            for javaCloseableSupertype in javaCloseableSupertypes where !supertypes.contains(javaCloseableSupertype) {
                supertypes.append(javaCloseableSupertype)
            }
            supertypes.sort(by: { $0.rawValue < $1.rawValue })
            symbols.setDirectSupertypes(supertypes, for: symbol)
            types.setNominalDirectSupertypes(supertypes, for: symbol)
        }
    }
}
