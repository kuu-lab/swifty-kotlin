extension CallTypeChecker {
    func canonicalMapEntrySymbol(sema: SemaModule, knownNames: KnownCompilerNames) -> SymbolID? {
        guard let entry = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsMapEntryFQName),
              sema.symbols.symbol(entry)?.kind == .interface
        else { return nil }
        return entry
    }

    private enum CollectionFallbackNode: Hashable {
        case type(TypeID)
        case parameter(SymbolID)
    }

    func collectionFallbackElementType(receiverID: ExprID, sema: SemaModule, interner: StringInterner) -> TypeID {
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let rangeElement = collectionFallbackRangeElement(
            receiverID: receiverID, receiverType: receiverType, sema: sema, interner: interner
        )
        let any = sema.types.anyType
        var words = [collectionFallbackTypeWord(any), collectionFallbackTypeWord(rangeElement), 0]
        var entrySymbol: SymbolID?
        if rangeElement == nil {
            entrySymbol = appendCollectionFallbackNodes(receiverType, sema: sema, interner: interner, to: &words)
            words[2] = entrySymbol == nil ? 0 : 1
        }

        switch LeanParser.collectionFallbackElement(words) {
        case let .element(type):
            return type
        case let .entry(key, value):
            guard let entrySymbol else {
                preconditionFailure("Lean selected an unavailable Map.Entry symbol")
            }
            return sema.types.make(.classType(ClassType(classSymbol: entrySymbol, args: [.out(key), .out(value)])))
        }
    }

    private func collectionFallbackRangeElement(
        receiverID: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let kind = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverID, receiverType: receiverType, sema: sema, interner: interner
        )
        guard (kind == .intRange || kind == .intProgression),
              let sourceType = sourceLevelRangeMemberLookupType(
                  receiverExpr: receiverID, receiverType: receiverType, sema: sema, interner: interner
              )
        else {
            return nil
        }
        return driver.helpers.iterableElementType(
            for: sourceType,
            isRangeExpr: true,
            isCharRangeExpr: sema.bindings.isCharRangeExpr(receiverID),
            sema: sema,
            interner: interner
        )
    }

    private func appendCollectionFallbackNodes(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        to words: inout [UInt64]
    ) -> SymbolID? {
        let knownNames = KnownCompilerNames(interner: interner)
        let kotlin = interner.intern("kotlin")
        var types: [TypeID] = []
        var indices: [CollectionFallbackNode: UInt64] = [:]
        var hasMap = false

        func enqueue(_ type: TypeID) -> UInt64 {
            let nonNull = sema.types.makeNonNullable(type)
            let node: CollectionFallbackNode
            if case let .typeParam(parameter) = sema.types.kind(of: nonNull) {
                node = .parameter(parameter.symbol)
            } else {
                node = .type(nonNull)
            }
            if let index = indices[node] { return index }
            let index = UInt64(types.count)
            indices[node] = index
            types.append(nonNull)
            return index
        }

        func appendChildren(_ children: [TypeID], tag: UInt64) {
            words.append(contentsOf: [tag, UInt64(children.count)])
            for child in children {
                words.append(enqueue(child))
            }
        }

        _ = enqueue(receiverType)
        var cursor = 0
        while cursor < types.count {
            let type = types[cursor]
            cursor += 1
            switch sema.types.kind(of: type) {
            case let .intersection(parts):
                appendChildren(parts, tag: 1)
            case let .typeParam(parameter):
                appendChildren(sema.symbols.typeParameterUpperBounds(for: parameter.symbol), tag: 3)
            case .classType:
                guard let (classType, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
                    words.append(0)
                    continue
                }
                let isMap = knownNames.isMapLikeSymbol(symbol)
                hasMap = hasMap || isMap
                let args = classType.args
                let primitive: TypeID? = if args.isEmpty,
                                            symbol.fqName.isEmpty || symbol.fqName == [kotlin, symbol.name] {
                    primitiveArrayElementType(className: symbol.name, sema: sema, interner: interner)
                } else {
                    nil
                }
                words.append(contentsOf: [
                    2, isMap ? 1 : 0, UInt64(args.count),
                    collectionFallbackProjectionWord(args.first),
                    collectionFallbackProjectionWord(args.dropFirst().first),
                    collectionFallbackTypeWord(primitive),
                ])
            default:
                words.append(0)
            }
        }
        return hasMap ? canonicalMapEntrySymbol(sema: sema, knownNames: knownNames) : nil
    }

    private func collectionFallbackProjectionWord(_ argument: TypeArg?) -> UInt64 {
        switch argument {
        case let .invariant(type), let .out(type), let .in(type): collectionFallbackTypeWord(type)
        case .star, nil: UInt64.max
        }
    }

    private func collectionFallbackTypeWord(_ type: TypeID?) -> UInt64 {
        type.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
    }
}
