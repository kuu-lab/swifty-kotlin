extension CallTypeChecker {
    func isUnsignedRandomExtensionVisible(
        _ symbol: SemanticSymbol,
        named calleeName: InternedString,
        ctx: TypeInferenceContext
    ) -> Bool {
        let interner = ctx.interner
        guard symbol.fqName.count == 3,
              symbol.fqName[0] == interner.intern("kotlin"),
              symbol.fqName[1] == interner.intern("random"),
              symbol.name == interner.intern("nextUInt") || symbol.name == interner.intern("nextULong")
        else { return true }
        guard let file = ctx.currentASTFile else { return false }

        let filePackage = file.packageFQName
        let (filePackageFirst, filePackageSecond) = filePackage.count == 2
            ? (encodeName(filePackage[0]), encodeName(filePackage[1]))
            : (0, 0)
        var imports: [UInt64] = []
        for declaration in file.imports where (2 ... 3).contains(declaration.path.count) {
            imports.append(encodeName(declaration.path[0]))
            imports.append(encodeName(declaration.path[1]))
            imports.append(declaration.path.count == 3 ? encodeName(declaration.path[2]) : 0)
            imports.append(declaration.alias.map(encodeName) ?? 0)
            imports.append(declaration.isWildcard ? 1 : 0)
        }
        return requireLeanResult(LeanParser.runScan(UnsignedRandomExtensionVisibilityInput(
            imports: imports,
            filePackageFirst: filePackageFirst,
            filePackageSecond: filePackageSecond,
            packageFirst: encodeName(symbol.fqName[0]),
            packageSecond: encodeName(symbol.fqName[1]),
            pathMember: encodeName(symbol.fqName[2]),
            declarationName: encodeName(symbol.name),
            calleeName: encodeName(calleeName)
        ))).visible
    }

    private func encodeName(_ name: InternedString) -> UInt64 {
        UInt64(UInt32(bitPattern: name.rawValue)) + 1
    }
}
