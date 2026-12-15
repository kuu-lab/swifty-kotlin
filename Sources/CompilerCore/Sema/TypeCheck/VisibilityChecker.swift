
struct VisibilityChecker {
    let symbols: SymbolTable
    let sourceManager: SourceManager?
    let diagnostics: DiagnosticEngine?
    let interner: StringInterner
    let invisibleAccessFiles: Set<Int32>

    init(
        symbols: SymbolTable,
        sourceManager: SourceManager? = nil,
        diagnostics: DiagnosticEngine? = nil,
        interner: StringInterner,
        invisibleAccessFiles: Set<Int32> = []
    ) {
        self.symbols = symbols
        self.sourceManager = sourceManager
        self.diagnostics = diagnostics
        self.interner = interner
        self.invisibleAccessFiles = invisibleAccessFiles
    }

    func isAccessible(
        _ symbol: SemanticSymbol,
        fromFile accessFileID: FileID,
        enclosingClass: SymbolID?,
        usageRange: SourceRange? = nil,
        receiverClass: SymbolID? = nil,
        receiverIsExplicit: Bool = false
    ) -> Bool {
        if symbol.flags.contains(.objectLiteralType) {
            guard !symbol.flags.contains(.importedLibrary),
                  let declarationFileID = symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file
            else {
                return false
            }
            return declarationFileID == accessFileID
        }
        if symbol.kind == .function || symbol.kind == .constructor {
            symbols.loadDeferredFunctionSignature(for: symbol.id)
        }
        if let package = symbols.jvmPackageAccess[symbol.id],
           symbols.jvmFilePackages[accessFileID] != package {
            return false
        }
        if let parent = symbols.parentSymbol(for: symbol.id),
           let owner = symbols.symbol(parent),
           !isAccessible(
                owner,
                fromFile: accessFileID,
                enclosingClass: enclosingClass,
                usageRange: usageRange
           ) {
            return false
        }
        // An implicit constructor inherits the effective visibility of its
        // owning class. This matters for a protected nested class: checking
        // the constructor as a protected member of that nested class would
        // incorrectly require the caller to subclass the nested class itself.
        if symbol.flags.contains(.constructorVisibilityInherited),
           let parent = symbols.parentSymbol(for: symbol.id),
           let ownerSymbol = symbols.symbol(parent) {
            return isAccessible(
                ownerSymbol,
                fromFile: accessFileID,
                enclosingClass: enclosingClass,
                usageRange: usageRange
            )
        }
        switch symbol.visibility {
        case .public:
            return true
        case .internal, .private:
            return isPrivateOrInternalAccessible(
                symbol,
                fromFile: accessFileID,
                enclosingClass: enclosingClass,
                usageRange: usageRange
            )
        case .protected:
            guard let ownerClass = symbols.parentSymbol(for: symbol.id) else {
                return false
            }
            if symbol.flags.contains(.constructorVisibilityInherited),
               let ownerSymbol = symbols.symbol(ownerClass) {
                return isAccessible(
                    ownerSymbol,
                    fromFile: accessFileID,
                    enclosingClass: enclosingClass,
                    usageRange: usageRange
                )
            }
            guard let enclosingClass else {
                return false
            }
            return LeanProtectedAccessDecision.isAccessible(
                symbol: symbol,
                declaringOwner: ownerClass,
                symbols: symbols,
                sourceManager: sourceManager,
                enclosingClass: enclosingClass,
                receiverClass: receiverClass,
                receiverIsExplicit: receiverIsExplicit
            )
        }
    }

    private func isPrivateOrInternalAccessible(
        _ symbol: SemanticSymbol,
        fromFile accessFileID: FileID,
        enclosingClass: SymbolID?,
        usageRange: SourceRange?
    ) -> Bool {
        let isPrivate = symbol.visibility == .private
        let parent = symbols.parentSymbol(for: symbol.id)
        let declarationFileID = isPrivate ? nil : symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file
        let privateDeclarationFileID = isPrivate ? symbol.declSite?.start.file : nil
        let privateCompanionAccess: Bool = isPrivate ? {
            guard let parent, let enclosingClass else { return false }
            if symbols.companionObjectSymbol(for: parent) == enclosingClass {
                return true
            }
            return symbols.companionObjectSymbol(for: enclosingClass) == parent
        }() : false
        let privateDeclaringScopeAccess = isPrivate
            ? parent.map { shareEnclosingClass(enclosingClass, $0) } ?? false
            : false
        let declarationIsBundledStdlib: Bool = {
            guard let sourceManager, let declarationFileID else { return false }
            return sourceManager.origin(of: declarationFileID)?.isBundledStdlib == true
        }()
        let accessIsBundledStdlib = !isPrivate && sourceManager?.origin(of: accessFileID)?.isBundledStdlib == true
        let usageIsSuppressed = !isPrivate && usageRange.map {
            diagnostics?.isSuppressed(code: "KSWIFTK-SEMA-0044", range: $0) == true
        } == true
        let input = PrivateInternalAccessInput(
            privateVisibility: isPrivate ? 1 : 0,
            localOrParameter: isLocalOrParameter(symbol.kind) ? 1 : 0,
            importedLibrary: symbol.flags.contains(.importedLibrary) ? 1 : 0,
            hasParent: parent == nil ? 0 : 1,
            companionAccess: privateCompanionAccess ? 1 : 0,
            declaringScopeAccess: privateDeclaringScopeAccess ? 1 : 0,
            hasPrivateDeclarationSite: privateDeclarationFileID == nil ? 0 : 1,
            samePrivateDeclarationFile: privateDeclarationFileID == accessFileID ? 1 : 0,
            declarationIsBundledStdlib: declarationIsBundledStdlib ? 1 : 0,
            accessIsBundledStdlib: accessIsBundledStdlib ? 1 : 0,
            invisibleAccessFile: !isPrivate && invisibleAccessFiles.contains(accessFileID.rawValue) ? 1 : 0,
            usageIsSuppressed: usageIsSuppressed ? 1 : 0
        )
        return LeanPrivateInternalAccess.isAccessible(input)
    }

    func isPublicAPI(_ symbol: SemanticSymbol, allowProtected: Bool = true) -> Bool {
        var current = symbol
        var allowProtected = allowProtected
        ownerChain: while true {
            if current.kind == .function || current.kind == .constructor {
                symbols.loadDeferredFunctionSignature(for: current.id)
            }
            let packageRestricted = symbols.jvmPackageAccess[current.id] != nil
            var inheritsOwner = current.flags.contains(.constructorVisibilityInherited)
            var publishedAPI = LeanPublicAPIVisibility.PublishedAPIStatus.unchecked
            while true {
                let action = LeanPublicAPIVisibility.next(
                    visibility: current.visibility,
                    allowProtected: allowProtected,
                    packageRestricted: packageRestricted,
                    inheritsOwner: inheritsOwner,
                    publishedAPI: publishedAPI
                )
                switch action {
                case .reject:
                    return false
                case .readPublishedAPI:
                    let isPublished = symbols.annotations(for: current.id).contains {
                        KnownCompilerAnnotation.publishedApi.matches($0.annotationFQName)
                    }
                    publishedAPI = isPublished ? .present : .absent
                case .inheritOwner:
                    if let owner = symbols.parentSymbol(for: current.id).flatMap(symbols.symbol) {
                        current = owner
                        continue ownerChain
                    }
                    inheritsOwner = false
                case .checkOwnerAllowingProtected:
                    guard let owner = symbols.parentSymbol(for: current.id).flatMap(symbols.symbol) else {
                        return true
                    }
                    current = owner
                    allowProtected = true
                    continue ownerChain
                }
            }
        }
    }

    private func isLocalOrParameter(_ kind: SymbolKind) -> Bool {
        kind == .local || kind == .valueParameter || kind == .label || kind == .typeParameter
    }

    /// `b` is the member's declaring owner; `a` is the use site's innermost
    /// enclosing class. A private member is reachable only from use sites
    /// lexically inside that owner — the owner itself or a nominal nested
    /// inside it. (The previous any-common-ancestor check additionally let an
    /// enclosing class reach private members of the declarations nested
    /// inside it — e.g. a local class's `private constructor` — and let
    /// sibling nested classifiers see each other's private members; both
    /// diverge from kotlinc — KUU-3880.)
    private func shareEnclosingClass(_ a: SymbolID?, _ b: SymbolID) -> Bool {
        guard let a else { return false }
        var scopeOwner = b
        if let ownerParent = symbols.parentSymbol(for: b),
           symbols.companionObjectSymbol(for: ownerParent) == b
               || symbols.companionBlockObjectSymbol(for: ownerParent, interner: interner) == b {
            scopeOwner = ownerParent
        }
        var current: SymbolID? = a
        var visited: Set<SymbolID> = []
        while let candidate = current, visited.insert(candidate).inserted {
            if candidate == scopeOwner { return true }
            current = symbols.parentSymbol(for: candidate)
        }
        return false
    }
}
