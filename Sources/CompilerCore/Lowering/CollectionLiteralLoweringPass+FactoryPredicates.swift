extension CollectionLiteralLoweringSupport {
    func isStdlibCollectionFactory(
        symbol: SymbolID?,
        lookup: CollectionLiteralLookupTables,
        sema: SemaModule?
    ) -> Bool {
        guard let sym = symbol,
              let resolved = sema?.symbols.symbol(sym)
        else {
            return true
        }
        let fqName = resolved.fqName
        return fqName == lookup.emptyListFQName
            || fqName == lookup.emptyArrayFQName
            || fqName == lookup.listOfFQName
            || fqName == lookup.mutableListOfFQName
            || fqName == lookup.arrayListOfFQName
            || fqName == lookup.listOfNotNullFQName
            || fqName == lookup.emptySetFQName
            || fqName == lookup.setOfFQName
            || fqName == lookup.setOfNotNullFQName
            || fqName == lookup.mutableSetOfFQName
            || fqName == lookup.linkedSetOfFQName
            || fqName == lookup.hashSetOfFQName
            || fqName == lookup.emptyMapFQName
            || fqName == lookup.mapOfFQName
            || fqName == lookup.mutableMapOfFQName
            || fqName == lookup.hashMapOfFQName
            || fqName == lookup.linkedMapOfFQName
    }

    func isStdlibCollectionConstructor(
        symbol: SymbolID?,
        className: InternedString,
        result: KIRExprID?,
        arena: KIRArena,
        sema: SemaModule?,
        interner: StringInterner
    ) -> Bool {
        guard let sema else { return true }
        let expectedFQName = [interner.intern("kotlin"), interner.intern("collections"), className]
        func matchesCollectionClass(_ info: SemanticSymbol) -> Bool {
            info.fqName == expectedFQName || (info.fqName.isEmpty && info.name == className)
        }
        func matchesCollectionSymbol(_ symbolID: SymbolID, visited: Set<SymbolID>) -> Bool {
            guard !visited.contains(symbolID),
                  let info = sema.symbols.symbol(symbolID) else {
                return false
            }
            if matchesCollectionClass(info) { return true }
            guard info.kind == .typeAlias,
                  let underlying = sema.symbols.typeAliasUnderlyingType(for: symbolID),
                  case let .classType(target) = sema.types.kind(of: underlying)
            else {
                return false
            }
            var nextVisited = visited
            nextVisited.insert(symbolID)
            return matchesCollectionSymbol(target.classSymbol, visited: nextVisited)
        }
        if let symbol, let resolved = sema.symbols.symbol(symbol) {
            if resolved.kind == .constructor,
               let owner = sema.symbols.parentSymbol(for: symbol) {
                return matchesCollectionSymbol(owner, visited: [])
            }
            return matchesCollectionClass(resolved)
                || resolved.fqName == expectedFQName + [interner.intern("<init>")]
        }
        if let result,
           let resultType = arena.exprType(result),
           let resultClass = resolveClassType(resultType, sema: sema),
           sema.symbols.symbol(resultClass.classSymbol) != nil {
            return matchesCollectionSymbol(resultClass.classSymbol, visited: [])
        }
        return true
    }

    func isStdlibCollectionConstructor(
        symbol: SymbolID?,
        className: InternedString,
        result: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext
    ) -> Bool {
        isStdlibCollectionConstructor(
            symbol: symbol, className: className, result: result,
            arena: module.arena, sema: ctx.sema, interner: ctx.interner
        )
    }

    func isStdlibArrayListConstructor(
        symbol: SymbolID?,
        callee: InternedString,
        lookup: CollectionLiteralLookupTables,
        sema: SemaModule?,
        interner: StringInterner
    ) -> Bool {
        let stdlibOwnerFQName = [
            lookup.kotlinName,
            interner.intern("collections"),
            lookup.arrayListName,
        ]
        // KUU-4448: resolved ctor calls keep the source callee name
        // (`ArrayList`), so the bare name alone cannot discriminate — a user
        // class that merely shares the simple name would otherwise lose its
        // object allocation to the runtime list factory. A resolved symbol is
        // authoritative; the bare name only covers calls that never bound a
        // symbol (the synthetic collection-constructor path).
        if let symbol,
           let resolved = sema?.symbols.symbol(symbol) {
            switch resolved.kind {
            case .constructor:
                return resolved.fqName == stdlibOwnerFQName + [lookup.initName]
            case .class, .typeAlias:
                return resolved.fqName == stdlibOwnerFQName
            default:
                return false
            }
        }
        return lookup.mutableListConstructorNames.contains(callee)
    }

    func stdlibMutableMapConstructorName(
        symbol: SymbolID?,
        callee: InternedString,
        result: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        arena: KIRArena,
        sema: SemaModule?,
        interner: StringInterner
    ) -> InternedString? {
        if lookup.mutableMapConstructorNames.contains(callee) {
            return isStdlibCollectionConstructor(
                symbol: symbol, className: callee, result: result,
                arena: arena, sema: sema, interner: interner
            ) ? callee : nil
        }
        guard let sema, let symbol,
              sema.symbols.symbol(symbol)?.kind == .constructor else {
            return nil
        }
        for className in [lookup.hashMapName, lookup.linkedHashMapName]
        where isStdlibCollectionConstructor(
            symbol: symbol, className: className, result: result,
            arena: arena, sema: sema, interner: interner
        ) {
            return className
        }
        return nil
    }

}

extension CollectionLiteralConstructionLoweringPass {

    private func isDelegatedCollectionConstructorCall(
        callee: InternedString, symbol: SymbolID?, argumentCount: Int, ctx: KIRContext
    ) -> Bool {
        guard callee == ctx.interner.intern("<init>"),
              let symbol,
              let signature = ctx.sema?.symbols.functionSignature(for: symbol)
        else { return false }
        return argumentCount == signature.parameterTypes.count + 1
    }

    private func constructsCollectionClass(
        _ expectedFQName: [InternedString], callee: InternedString, symbol: SymbolID?,
        result: KIRExprID?, module: KIRModule, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        if let symbol,
           sema.symbols.symbol(symbol)?.kind == .constructor,
           let owner = sema.symbols.parentSymbol(for: symbol),
           let ownerInfo = sema.symbols.symbol(owner),
           ownerInfo.fqName == expectedFQName
        {
            return true
        }
        guard callee == interner.intern("<init>"),
              let result,
              let resultType = module.arena.exprType(result),
              let resultClass = resolveClassType(resultType, sema: sema),
              let resultInfo = sema.symbols.symbol(resultClass.classSymbol)
        else {
            return false
        }
        return resultInfo.fqName == expectedFQName
    }

    func isHashSetConstructor(
        callee: InternedString,
        symbol: SymbolID?,
        arguments: [KIRExprID],
        result: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        // Delegated `super(...)` / `this(...)` calls initialize an existing
        // receiver. Their source constructor bodies must run; a factory would
        // allocate a different set and count `this` as a value argument.
        guard !isDelegatedCollectionConstructorCall(
            callee: callee, symbol: symbol, argumentCount: arguments.count, ctx: ctx
        ) else { return false }
        if callee == lookup.hashSetName {
            return isStdlibCollectionConstructor(
                symbol: symbol, className: lookup.hashSetName,
                result: result, module: module, ctx: ctx
            )
        }
        guard let sema = ctx.sema else { return false }
        let expectedFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("collections"),
            lookup.hashSetName,
        ]
        return constructsCollectionClass(
            expectedFQName, callee: callee, symbol: symbol, result: result,
            module: module, sema: sema, interner: ctx.interner
        )
    }

    /// KUU-1361: `java.util.TreeSet`/`java.util.TreeMap` constructors are
    /// recognized strictly by owner FQName — unlike `isHashSetConstructor`
    /// there is no bare-name match, so user classes that happen to share the
    /// `TreeSet`/`TreeMap` simple name keep their own semantics.
    private func isJavaUtilSortedConstructor(
        callee: InternedString,
        symbol: SymbolID?,
        arguments: [KIRExprID],
        result: KIRExprID?,
        module: KIRModule,
        className: InternedString,
        ctx: KIRContext
    ) -> Bool {
        guard let sema = ctx.sema else { return false }
        // Same delegated `super(...)` / `this(...)` exclusion as
        // `isHashSetConstructor`: a factory here would drop the subclass's
        // comparator into a discarded box instead of running `__kk_tree_*_init`.
        guard !isDelegatedCollectionConstructorCall(
            callee: callee, symbol: symbol, argumentCount: arguments.count, ctx: ctx
        ) else { return false }
        let expectedFQName = [
            ctx.interner.intern("java"),
            ctx.interner.intern("util"),
            className,
        ]
        return constructsCollectionClass(
            expectedFQName, callee: callee, symbol: symbol, result: result,
            module: module, sema: sema, interner: ctx.interner
        )
    }

    func isTreeSetConstructor(
        callee: InternedString,
        symbol: SymbolID?,
        arguments: [KIRExprID],
        result: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        isJavaUtilSortedConstructor(
            callee: callee, symbol: symbol, arguments: arguments,
            result: result, module: module, className: lookup.treeSetName, ctx: ctx
        )
    }

    func isTreeMapConstructor(
        callee: InternedString,
        symbol: SymbolID?,
        arguments: [KIRExprID],
        result: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        isJavaUtilSortedConstructor(
            callee: callee, symbol: symbol, arguments: arguments,
            result: result, module: module, className: lookup.treeMapName, ctx: ctx
        )
    }

    enum TreeSetConstructorKind {
        case emptyOrComparator
        case collection
        case sortedSet
    }

    enum TreeMapConstructorKind {
        case emptyOrComparator
        case map
        case sortedMap
    }

    private enum SortedConstructorArgumentKind {
        case sorted
        case comparator
        case collection
    }

    private func sortedConstructorArgumentKind(
        symbol: SymbolID?,
        argument: KIRExprID,
        sortedSimpleNames: Set<String>,
        collectionSimpleNames: Set<String>,
        module: KIRModule,
        ctx: KIRContext
    ) -> SortedConstructorArgumentKind? {
        guard let sema = ctx.sema else { return nil }
        // Always retain both candidate positions, even for unresolved
        // constructors or signatures without a declared parameter.
        let declaredCandidate: SemanticSymbol?
        if let symbol,
           let paramType = sema.symbols.functionSignature(for: symbol)?.parameterTypes.first
        {
            declaredCandidate = resolveClassTypeSymbol(paramType, sema: sema)?.symbol
        } else {
            declaredCandidate = nil
        }
        let actualCandidate = module.arena.exprType(argument).flatMap {
            resolveClassTypeSymbol($0, sema: sema)?.symbol
        }
        for candidate in [declaredCandidate, actualCandidate] {
            guard let candidate else { continue }
            let simpleName = ctx.interner.resolve(candidate.fqName.last ?? candidate.name)
            if sortedSimpleNames.contains(simpleName) {
                return .sorted
            }
            if simpleName == "Comparator" {
                return .comparator
            }
            if collectionSimpleNames.contains(simpleName) {
                return .collection
            }
        }
        return nil
    }

    func treeSetConstructorKind(
        symbol: SymbolID?,
        arguments: [KIRExprID],
        module: KIRModule,
        state: CollectionRewriteState,
        ctx: KIRContext
    ) -> TreeSetConstructorKind {
        // Constructor calls carry the freshly allocated `this` as
        // `arguments[0]` (kk_object_new); the declared parameters follow.
        guard arguments.count >= 2, let argument = arguments.last else {
            return .emptyOrComparator
        }
        let kind = sortedConstructorArgumentKind(
            symbol: symbol,
            argument: argument,
            sortedSimpleNames: ["SortedSet", "NavigableSet", "TreeSet"],
            collectionSimpleNames: [
                "Collection", "MutableCollection", "Iterable", "MutableIterable",
                "Set", "MutableSet", "HashSet", "LinkedHashSet",
                "AbstractSet", "AbstractMutableSet",
                "List", "MutableList", "ArrayList", "AbstractList", "AbstractMutableList",
                "Sequence",
            ],
            module: module,
            ctx: ctx
        )
        switch kind {
        case .some(.sorted):
            return .sortedSet
        case .some(.collection):
            return .collection
        case .some(.comparator):
            return .emptyOrComparator
        default:
            if state.setExprIDs.contains(argument.rawValue)
                || state.listExprIDs.contains(argument.rawValue)
                || state.arrayExprIDs.contains(argument.rawValue)
            {
                return .collection
            }
            return .emptyOrComparator
        }
    }

    func treeMapConstructorKind(
        symbol: SymbolID?,
        arguments: [KIRExprID],
        module: KIRModule,
        state: CollectionRewriteState,
        ctx: KIRContext
    ) -> TreeMapConstructorKind {
        guard arguments.count >= 2, let argument = arguments.last else {
            return .emptyOrComparator
        }
        let kind = sortedConstructorArgumentKind(
            symbol: symbol,
            argument: argument,
            sortedSimpleNames: ["SortedMap", "NavigableMap", "TreeMap"],
            collectionSimpleNames: [
                "Map", "MutableMap", "HashMap", "LinkedHashMap",
                "AbstractMap", "AbstractMutableMap",
            ],
            module: module,
            ctx: ctx
        )
        switch kind {
        case .some(.sorted):
            return .sortedMap
        case .some(.collection):
            return .map
        case .some(.comparator):
            return .emptyOrComparator
        default:
            if state.mapExprIDs.contains(argument.rawValue) {
                return .map
            }
            return .emptyOrComparator
        }
    }

    func linkedHashMapAccessOrderArgument(
        symbol: SymbolID?,
        arguments: [KIRExprID],
        module: KIRModule,
        ctx: KIRContext
    ) -> KIRExprID? {
        guard let sema = ctx.sema,
              let last = arguments.last,
              arguments.count >= 3,
              let argumentType = module.arena.exprType(last),
              case .primitive(.boolean, _) = sema.types.kind(of: argumentType)
        else { return nil }
        if let symbol,
           let signature = sema.symbols.functionSignature(for: symbol),
           sema.symbols.symbol(symbol)?.kind == .constructor
        {
            return signature.parameterTypes.count == 3 ? last : nil
        }
        return last
    }

    func primitiveBoxCalleeName(
        for type: TypeID,
        types: TypeSystem,
        symbols: SymbolTable? = nil,
        interner: StringInterner
    ) -> InternedString? {
        let kind = resolveValueClassKind(types.kind(of: type), types: types, symbols: symbols)
        return BoxingCalleeTable(interner: interner).boxCallee(for: kind, requireNonNull: false)
    }

    func isStdlibCollectionFactory(
        symbol: SymbolID?,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        isStdlibCollectionFactory(symbol: symbol, lookup: lookup, sema: ctx.sema)
    }

    func isStdlibArrayListConstructor(
        symbol: SymbolID?,
        callee: InternedString,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        isStdlibArrayListConstructor(
            symbol: symbol, callee: callee, lookup: lookup, sema: ctx.sema, interner: ctx.interner
        )
    }

    func isStdlibArrayFactoryCall(
        symbol: SymbolID?,
        callee: InternedString,
        lookup: CollectionLiteralLookupTables,
        ctx: KIRContext
    ) -> Bool {
        if lookup.arrayOfFactoryNames.contains(callee),
           isStdlibCollectionFactory(symbol: symbol, lookup: lookup, ctx: ctx)
        {
            return true
        }
        return isSourceBackedPrimitiveArrayFactory(
            symbol,
            sema: ctx.sema,
            interner: ctx.interner
        )
    }

    func isCollectionCopyConstructorArgument(
        _ argument: KIRExprID,
        module: KIRModule,
        ctx: KIRContext
    ) -> Bool {
        guard let sema = ctx.sema,
              let argumentType = module.arena.exprType(argument)
        else {
            return false
        }

        let nonNullType = sema.types.makeNonNullable(argumentType)
        var classType = nonNullType
        if case let .typeParam(typeParam) = sema.types.kind(of: nonNullType) {
            classType = sema.symbols.typeParameterUpperBounds(for: typeParam.symbol)
                .map { sema.types.makeNonNullable($0) }
                .first { resolveClassTypeSymbol($0, sema: sema) != nil } ?? nonNullType
        }
        guard let (_, symbol) = resolveClassTypeSymbol(classType, sema: sema) else {
            return false
        }
        let collectionFQName = ["kotlin", "collections", "Collection"].map { ctx.interner.intern($0) }
        var pending = [symbol.id]
        var visited: Set<SymbolID> = []
        while let current = pending.popLast() {
            guard visited.insert(current).inserted else { continue }
            if sema.symbols.symbol(current)?.fqName == collectionFQName { return true }
            pending.append(contentsOf: sema.symbols.directSupertypes(for: current))
        }

        let kotlinCollectionsFQName = [ctx.interner.intern("kotlin"), ctx.interner.intern("collections")]
        let javaUtilFQName = [ctx.interner.intern("java"), ctx.interner.intern("util")]
        let packageFQName = Array(symbol.fqName.dropLast())
        guard symbol.fqName.count >= 3,
              packageFQName == kotlinCollectionsFQName || packageFQName == javaUtilFQName
        else {
            return false
        }

        let simpleName = symbol.fqName.last ?? symbol.name
        switch ctx.interner.resolve(simpleName) {
        case "List", "MutableList", "ArrayList",
             "AbstractList", "AbstractMutableList",
             "Set", "MutableSet", "HashSet", "LinkedHashSet",
             "AbstractSet", "AbstractMutableSet",
             "Collection", "MutableCollection",
             "AbstractCollection", "AbstractMutableCollection",
             "SortedSet", "NavigableSet", "TreeSet":
            return true
        default:
            return false
        }
    }

    func isSourceBacked(
        symbol: SymbolID?,
        ctx: KIRContext
    ) -> Bool {
        guard let symbol,
              let sema = ctx.sema,
              sema.symbols.symbol(symbol) != nil
        else {
            return false
        }
        return sema.symbols.isSourceBackedSymbol(symbol)
    }

    func isNonStdlibDeclaration(
        symbol: SymbolID?,
        ctx: KIRContext
    ) -> Bool {
        guard let symbol,
              let decl = ctx.sema?.symbols.symbol(symbol)
        else {
            return false
        }
        return decl.fqName.first != ctx.interner.intern("kotlin")
    }

    func sequenceExtensionSimpleName(
        symbol: SymbolID?,
        sema: SemaModule?,
        interner: StringInterner
    ) -> InternedString? {
        guard let symbol,
              let sema,
              let decl = sema.symbols.symbol(symbol),
              decl.kind == .function,
              decl.fqName.count == 3,
              decl.fqName[0] == interner.intern("kotlin")
        else {
            return nil
        }
        let sequencesPackage = interner.intern("sequences")
        let collectionsPackage = interner.intern("collections")
        guard decl.fqName[1] == sequencesPackage || decl.fqName[1] == collectionsPackage else {
            return nil
        }
        return decl.fqName[2]
    }

}
