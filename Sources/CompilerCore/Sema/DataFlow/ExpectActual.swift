import Foundation

struct ExpectActualSourceDeclarations {
    var functionsByRange: [SourceRange: [FunDecl]] = [:]
    var propertiesByRange: [SourceRange: [PropertyDecl]] = [:]
}

private struct ExpectActualTypeShapeBuffer {
    static let nodeWidth = 9

    var nodes: [UInt64] = []
    var edges: [UInt64] = []
    var nominalSymbols: Set<SymbolID> = []

    private var nodeByType: [TypeID: Int] = [:]

    mutating func append(_ type: TypeID, types: TypeSystem) -> Int {
        if let existing = nodeByType[type] {
            return existing
        }

        let nodeIndex = nodes.count / Self.nodeWidth
        nodes.append(contentsOf: repeatElement(0, count: Self.nodeWidth))
        nodeByType[type] = nodeIndex
        let kind = types.kind(of: type)

        switch kind {
        case .error:
            set(tag: 0, at: nodeIndex)
        case .unit:
            set(tag: 1, at: nodeIndex)
        case .nullableUnit:
            set(tag: 2, at: nodeIndex)
        case .platformUnit:
            set(tag: 3, at: nodeIndex)
        case let .nothing(nullability):
            set(tag: 4, nullability: nullability, at: nodeIndex)
        case let .any(nullability):
            set(tag: 5, nullability: nullability, at: nodeIndex)
        case let .stringStruct(nullability):
            set(tag: 6, nullability: nullability, at: nodeIndex)
        case let .primitive(primitive, nullability):
            let primitiveTag: UInt64 = switch primitive {
            case .boolean: 0
            case .char: 1
            case .int: 2
            case .long: 3
            case .float: 4
            case .double: 5
            case .uint: 6
            case .ulong: 7
            case .ubyte: 8
            case .ushort: 9
            case .byte: 10
            case .short: 11
            }
            set(tag: 7, nullability: nullability, payload: primitiveTag, at: nodeIndex)
        case let .typeParam(parameter):
            set(
                tag: 8,
                nullability: parameter.nullability,
                payload: Self.symbolKey(parameter.symbol),
                at: nodeIndex
            )
        case let .classType(classType):
            nominalSymbols.insert(classType.classSymbol)
            let edgeStart = edges.count / 2
            reserveEdges(classType.args.count)
            for (offset, argument) in classType.args.enumerated() {
                append(argument, types: types, edgeIndex: edgeStart + offset)
            }
            set(
                tag: 9,
                nullability: classType.nullability,
                payload: Self.symbolKey(classType.classSymbol),
                edgeStart: UInt64(edgeStart),
                childCount: UInt64(classType.args.count),
                at: nodeIndex
            )
        case let .functionType(function):
            let edgeStart = edges.count / 2
            var children = function.contextReceivers
            if let receiver = function.receiver {
                children.append(receiver)
            }
            children.append(contentsOf: function.params)
            children.append(function.returnType)
            reserveEdges(children.count)
            for (offset, childType) in children.enumerated() {
                let child = append(childType, types: types)
                setEdge(kind: 0, child: child, at: edgeStart + offset)
            }
            set(
                tag: 10,
                nullability: function.nullability,
                isSuspend: function.isSuspend,
                contextCount: UInt64(function.contextReceivers.count),
                receiverPresent: function.receiver == nil ? 0 : 1,
                parameterCount: UInt64(function.params.count),
                edgeStart: UInt64(edgeStart),
                childCount: UInt64(children.count),
                at: nodeIndex
            )
        case let .kClassType(kClass):
            let edgeStart = edges.count / 2
            reserveEdges(1)
            let child = append(kClass.argument, types: types)
            setEdge(kind: 0, child: child, at: edgeStart)
            set(
                tag: 11,
                nullability: kClass.nullability,
                edgeStart: UInt64(edgeStart),
                childCount: 1,
                at: nodeIndex
            )
        case let .intersection(parts):
            let edgeStart = edges.count / 2
            reserveEdges(parts.count)
            for (offset, part) in parts.enumerated() {
                let child = append(part, types: types)
                setEdge(kind: 0, child: child, at: edgeStart + offset)
            }
            set(
                tag: 12,
                edgeStart: UInt64(edgeStart),
                childCount: UInt64(parts.count),
                at: nodeIndex
            )
        }
        return nodeIndex
    }

    mutating func appendTypeArguments(_ arguments: [TypeArg], types: TypeSystem) -> Int {
        let nodeIndex = nodes.count / Self.nodeWidth
        nodes.append(contentsOf: repeatElement(0, count: Self.nodeWidth))
        let edgeStart = edges.count / 2
        reserveEdges(arguments.count)
        for (offset, argument) in arguments.enumerated() {
            append(argument, types: types, edgeIndex: edgeStart + offset)
        }
        set(
            tag: 13,
            edgeStart: UInt64(edgeStart),
            childCount: UInt64(arguments.count),
            at: nodeIndex
        )
        return nodeIndex
    }

    private mutating func append(_ argument: TypeArg, types: TypeSystem, edgeIndex: Int) {
        switch argument {
        case let .invariant(type):
            let child = append(type, types: types)
            setEdge(kind: 0, child: child, at: edgeIndex)
        case let .out(type):
            let child = append(type, types: types)
            setEdge(kind: 1, child: child, at: edgeIndex)
        case let .in(type):
            let child = append(type, types: types)
            setEdge(kind: 2, child: child, at: edgeIndex)
        case .star:
            setEdge(kind: 3, child: 0, at: edgeIndex)
        }
    }

    private mutating func reserveEdges(_ count: Int) {
        edges.append(contentsOf: repeatElement(0, count: count * 2))
    }

    private mutating func setEdge(kind: UInt64, child: Int, at edgeIndex: Int) {
        let base = edgeIndex * 2
        edges[base] = kind
        edges[base + 1] = UInt64(child)
    }

    private mutating func set(
        tag: UInt64,
        nullability: Nullability? = nil,
        payload: UInt64 = 0,
        isSuspend: Bool = false,
        contextCount: UInt64 = 0,
        receiverPresent: UInt64 = 0,
        parameterCount: UInt64 = 0,
        edgeStart: UInt64 = 0,
        childCount: UInt64 = 0,
        at nodeIndex: Int
    ) {
        let base = nodeIndex * Self.nodeWidth
        nodes[base] = tag
        nodes[base + 1] = nullability.map(Self.nullabilityCode) ?? 0
        nodes[base + 2] = payload
        nodes[base + 3] = isSuspend ? 1 : 0
        nodes[base + 4] = contextCount
        nodes[base + 5] = receiverPresent
        nodes[base + 6] = parameterCount
        nodes[base + 7] = edgeStart
        nodes[base + 8] = childCount
    }

    private static func nullabilityCode(_ nullability: Nullability) -> UInt64 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    static func symbolKey(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }
}

extension DataFlowSemaPhase {
    func validateExpectActualMatching(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        commonModuleMode: Bool
    ) {
        var deferred: [(expect: SymbolID, actual: SymbolID)] = []
        validateExpectActualMatching(
            ast: ast,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: interner,
            commonModuleMode: commonModuleMode,
            deferredInferredTypePairs: &deferred
        )
    }

    func validateExpectActualMatching(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        commonModuleMode: Bool,
        deferredInferredTypePairs: inout [(expect: SymbolID, actual: SymbolID)]
    ) {
        // Compact-indexed libraries register shells only when a lookup
        // reaches them, and this check runs before body analysis — an
        // imported expect no earlier query touched would escape validation
        // and its compiled stub would link silently (KUU-3969). Claim every
        // pending expect entry so the check sees the full expect surface.
        symbols.drainIndexedExpectEntries()
        let expects = symbols.allSymbols().filter { sym in
            sym.flags.contains(.expectDeclaration)
                && (sym.declSite != nil || sym.flags.contains(.importedLibrary))
        }.map { symbol in
            (
                symbol: symbol,
                nestingDepth: expectActualNestingDepth(of: symbol.id, symbols: symbols)
            )
        }.sorted { lhs, rhs in
            if lhs.nestingDepth != rhs.nestingDepth {
                return lhs.nestingDepth < rhs.nestingDepth
            }
            return lhs.symbol.id.rawValue < rhs.symbol.id.rawValue
        }.map { $0.symbol }
        guard !expects.isEmpty else { return }
        let functionDeclarationsByRange = Dictionary(grouping: ast.arena.declarations().compactMap { decl -> FunDecl? in
            guard case let .funDecl(function) = decl else { return nil }
            return function
        }, by: \.range)
        var sourceDeclarations = ExpectActualSourceDeclarations(
            functionsByRange: functionDeclarationsByRange
        )
        sourceDeclarations.propertiesByRange = Dictionary(grouping: ast.arena.declarations().compactMap { decl -> PropertyDecl? in
            guard case let .propertyDecl(property) = decl else { return nil }
            return property
        }, by: \.range)
        for expectSym in expects {
            var expectationOwner: SymbolID? = expectSym.id
            var isOptionalExpectation = false
            while let owner = expectationOwner {
                if symbols.annotations(for: owner).contains(where: {
                    KnownCompilerAnnotation.optionalExpectation.matches($0.annotationFQName)
                }) {
                    isOptionalExpectation = true
                    break
                }
                expectationOwner = symbols.parentSymbol(for: owner)
            }
            let actuals = symbols.lookupAll(fqName: expectSym.fqName)
                .compactMap { symbols.symbol($0) }
                .filter { actual in
                    guard actual.flags.contains(.actualDeclaration) else {
                        return false
                    }
                    if expectSym.flags.contains(.importedLibrary),
                       actual.flags.contains(.importedLibrary)
                    {
                        return false
                    }
                    return true
                }

            let aliasTargetMembers = actualTypeAliasMembers(
                for: expectSym,
                symbols: symbols,
                types: types
            )
            let aliasTargetMemberIDs = Set(aliasTargetMembers.map(\.id))
            let candidates = (actuals + aliasTargetMembers).filter { actual in
                actual.kind == expectSym.kind
                    || (expectSym.kind == .annotationClass && actual.kind == .typeAlias)
                    || (expectSym.kind == .class && actual.kind == .typeAlias)
            }
                .filter { actual in
                    actual.flags.contains(.actualDeclaration) || aliasTargetMemberIDs.contains(actual.id)
            }
                .sorted(by: { $0.id.rawValue < $1.id.rawValue })

            let compatibleCandidates = candidates.filter { actual in
                areExpectActualCompatible(
                    expect: expectSym,
                    actual: actual,
                    symbols: symbols,
                    types: types,
                    sourceDeclarations: sourceDeclarations,
                    allowDeferredInferredActualTypes: true
                )
            }

            let rendered = expectSym.fqName
                .map { interner.resolve($0) }
                .joined(separator: ".")

            guard let actualSym = compatibleCandidates.first else {
                if commonModuleMode, actuals.isEmpty {
                    continue
                }

                guard !isOptionalExpectation else {
                    continue
                }

                let candidateCount = candidates.count
                let compatibleCount = compatibleCandidates.count

                var diagnosticMessage = "Missing matching 'actual' declaration for expect symbol '\(rendered)'."
                if candidateCount == 0 {
                    diagnosticMessage += " No actual candidates found with same FQ name."
                } else if compatibleCount == 0 {
                    diagnosticMessage += " Found \(candidateCount) actual candidates but none were compatible."
                }

                if !candidates.isEmpty {
                    let candidateKinds = candidates.map { "\($0.kind)" }.joined(separator: ", ")
                    diagnosticMessage += " Candidate kinds: [\(candidateKinds)]."
                }

                diagnostics.error(
                    "KSWIFTK-MPP-UNRESOLVED",
                    diagnosticMessage,
                    range: expectSym.declSite
                )
                continue
            }

            if compatibleCandidates.count > 1 {
                diagnostics.error(
                    "KSWIFTK-MPP-AMBIGUOUS",
                    "Multiple matching 'actual' declarations found for expect symbol '\(rendered)'.",
                    range: expectSym.declSite
                )
                continue
            }

            symbols.setExpectActualLink(expect: expectSym.id, actual: actualSym.id)
            if isDeferredInferredTypePair(
                expect: expectSym,
                actual: actualSym,
                sourceDeclarations: sourceDeclarations,
                symbols: symbols,
                types: types
            ) {
                // The link was made while the actual's type was still a header
                // placeholder; body analysis publishes the inferred type, after
                // which verifyDeferredExpectActualTypes re-checks it for real.
                deferredInferredTypePairs.append((expect: expectSym.id, actual: actualSym.id))
            }
            inheritAbstractActualMemberFlags(
                expectOwner: expectSym,
                actualOwner: actualSym,
                functionDeclarationsByRange: functionDeclarationsByRange,
                symbols: symbols,
                types: types
            )
        }
    }

    private func inheritAbstractActualMemberFlags(
        expectOwner: SemanticSymbol,
        actualOwner: SemanticSymbol,
        functionDeclarationsByRange: [SourceRange: [FunDecl]],
        symbols: SymbolTable,
        types: TypeSystem
    ) {
        guard expectOwner.kind == .class,
              actualOwner.kind == .class,
              expectOwner.flags.contains(.abstractType),
              actualOwner.flags.contains(.abstractType)
        else {
            return
        }

        // Query only source functions of the matched abstract classes. Imported
        // shells have no AST body to inspect, and querying every symbol's parent
        // would force the entire lazy metadata library to materialize.
        let sourceFunctions = symbols.children(ofFQName: expectOwner.fqName)
            .compactMap { symbols.symbol($0) }
            .filter { $0.kind == .function && $0.declSite != nil }
        let expectedFunctions = sourceFunctions.filter {
            symbols.parentSymbol(for: $0.id) == expectOwner.id
        }
        let actualFunctions = sourceFunctions.filter {
            $0.flags.contains(.actualDeclaration)
                && symbols.parentSymbol(for: $0.id) == actualOwner.id
        }

        for expectFunction in expectedFunctions {
            guard let expectDeclaration = functionDeclaration(
                for: expectFunction,
                in: functionDeclarationsByRange
            ), isBodylessNonRuntimeBridge(expectDeclaration),
                let expectSignature = symbols.functionSignature(for: expectFunction.id)
            else {
                continue
            }

            for actualFunction in actualFunctions where actualFunction.fqName == expectFunction.fqName {
                guard let actualDeclaration = functionDeclaration(
                    for: actualFunction,
                    in: functionDeclarationsByRange
                ), isBodylessNonRuntimeBridge(actualDeclaration),
                    let actualSignature = symbols.functionSignature(for: actualFunction.id),
                    expectActualFunctionSignaturesMatch(
                        expectSig: expectSignature,
                        expectSymbol: expectFunction,
                        actualSig: actualSignature,
                        actualSymbol: actualFunction,
                        symbols: symbols,
                        types: types
                    )
                else {
                    continue
                }

                // In an abstract expect class, a bodyless member is an abstract
                // contract even when the expect source omits the modifier. The
                // matching actual member inherits that modality in Kotlin MPP.
                symbols.insertFlags(.abstractType, for: actualFunction.id)
            }
        }
    }

    private func functionDeclaration(
        for symbol: SemanticSymbol,
        in declarationsByRange: [SourceRange: [FunDecl]]
    ) -> FunDecl? {
        guard let declSite = symbol.declSite else { return nil }
        return declarationsByRange[declSite]?.first { $0.name == symbol.name }
    }

    private func isBodylessNonRuntimeBridge(_ function: FunDecl) -> Bool {
        function.body == .unit
            && !function.modifiers.contains(.external)
            && !hasCompilerAnnotation(.ksSymbolName, on: function.annotations)
    }

    private func expectActualNestingDepth(of symbol: SymbolID, symbols: SymbolTable) -> Int {
        var depth = 0
        var current = symbols.parentSymbol(for: symbol)
        var visited: Set<SymbolID> = [symbol]
        while let parent = current, visited.insert(parent).inserted {
            depth += 1
            current = symbols.parentSymbol(for: parent)
        }
        return depth
    }

    private func actualTypeAliasMembers(
        for expectMember: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> [SemanticSymbol] {
        guard let expectOwnerID = symbols.parentSymbol(for: expectMember.id),
              let expectOwner = symbols.symbol(expectOwnerID),
              expectOwner.flags.contains(.expectDeclaration),
              let actualAliasID = symbols.actualSymbol(for: expectOwnerID),
              let actualAlias = symbols.symbol(actualAliasID),
              actualAlias.kind == .typeAlias,
              let actualOwnerID = actualTypeAliasTargetClassSymbol(
                  for: actualAlias,
                  symbols: symbols,
                  types: types
              ),
              let actualOwner = symbols.symbol(actualOwnerID)
        else {
            return []
        }

        let memberFQName = actualOwner.fqName + [expectMember.name]
        return symbols.lookupAll(fqName: memberFQName).compactMap { symbols.symbol($0) }
            .filter {
                $0.kind == expectMember.kind
                    && symbols.parentSymbol(for: $0.id) == actualOwnerID
            }
    }

    private func actualTypeAliasTargetClassSymbol(
        for alias: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> SymbolID? {
        var currentAlias = alias
        var visited: Set<SymbolID> = []
        while visited.insert(currentAlias.id).inserted,
              let underlyingType = symbols.typeAliasUnderlyingType(for: currentAlias.id),
              case let .classType(classType) = types.kind(of: underlyingType),
              classType.nullability == .nonNull,
              let target = symbols.symbol(classType.classSymbol)
        {
            guard target.kind == .typeAlias else {
                if target.flags.contains(.expectDeclaration),
                   let actualID = symbols.actualSymbol(for: target.id),
                   let actualTarget = symbols.symbol(actualID),
                   actualTarget.kind == .class
                {
                    return actualID
                }
                return target.kind == .class ? target.id : nil
            }
            currentAlias = target
        }
        return nil
    }

    func verifyDeferredExpectActualTypes(
        _ pairs: [(expect: SymbolID, actual: SymbolID)],
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        for pair in pairs {
            guard let expectSym = symbols.symbol(pair.expect),
                  let actualSym = symbols.symbol(pair.actual)
            else {
                continue
            }
            guard areExpectActualCompatible(
                expect: expectSym,
                actual: actualSym,
                symbols: symbols,
                types: types
            ) else {
                let rendered = expectSym.fqName
                    .map { interner.resolve($0) }
                    .joined(separator: ".")
                diagnostics.error(
                    "KSWIFTK-MPP-UNRESOLVED",
                    "Missing matching 'actual' declaration for expect symbol '\(rendered)'. The actual declaration's inferred type is not compatible with the expect declaration.",
                    range: expectSym.declSite
                )
                continue
            }
        }
    }

    private func areExpectActualCompatible(
        expect: SemanticSymbol,
        actual: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        sourceDeclarations: ExpectActualSourceDeclarations = ExpectActualSourceDeclarations(),
        allowDeferredInferredActualTypes: Bool = false
    ) -> Bool {
        if expect.kind == .annotationClass, actual.kind == .typeAlias {
            guard let resolvedType = symbols.typeAliasUnderlyingType(for: actual.id) else {
                return false
            }

            if case let .classType(classType) = types.kind(of: resolvedType) {
                guard classType.nullability == .nonNull,
                      let underlyingSymbol = symbols.symbol(classType.classSymbol)
                else {
                    return false
                }
                return underlyingSymbol.kind == .annotationClass
            }
            return false
        }

        if expect.kind == .class, actual.kind == .typeAlias {
            let expectTypeParameters = types.nominalTypeParameterSymbols(for: expect.id)
            let aliasTypeParameters = symbols.typeAliasTypeParameters(for: actual.id)
            guard let targetClassID = actualTypeAliasTargetClassSymbol(
                for: actual,
                symbols: symbols,
                types: types
            ), let targetClass = symbols.symbol(targetClassID),
                let underlyingType = symbols.typeAliasUnderlyingType(for: actual.id),
                case let .classType(underlyingClassType) = types.kind(of: underlyingType),
                expectTypeParameters.count == aliasTypeParameters.count,
                let immediateTarget = symbols.symbol(underlyingClassType.classSymbol),
                underlyingClassType.args.count == (immediateTarget.kind == .typeAlias
                    ? symbols.typeAliasTypeParameters(for: immediateTarget.id).count
                    : types.nominalTypeParameterSymbols(for: immediateTarget.id).count),
                expect.flags.contains(.valueType) == targetClass.flags.contains(.valueType)
            else {
                return false
            }

            let typeParameterMapping = Dictionary(uniqueKeysWithValues: zip(expectTypeParameters, aliasTypeParameters))
            return expectActualTypeBoundListsMatch(
                expectTypeParameters.map { symbols.typeParameterUpperBounds(for: $0) },
                aliasTypeParameters.map { symbols.typeParameterUpperBounds(for: $0) },
                typeParamMapping: typeParameterMapping,
                symbols: symbols,
                types: types
            )
        }

        switch expect.kind {
        case .function, .constructor:
            guard let expectSig = symbols.functionSignature(for: expect.id),
                  let actualSig = symbols.functionSignature(for: actual.id)
            else {
                return false
            }
            return expectActualFunctionSignaturesMatch(
                expectSig: expectSig,
                expectSymbol: expect,
                actualSig: actualSig,
                actualSymbol: actual,
                symbols: symbols,
                types: types,
                deferActualReturnType: allowDeferredInferredActualTypes
                    && isDeferredInferredActualReturnType(
                        actual,
                        actualSig: actualSig,
                        functionsByRange: sourceDeclarations.functionsByRange,
                        types: types
                    )
            )

        case .property, .field:
            guard let expectType = symbols.propertyType(for: expect.id),
                  let actualType = symbols.propertyType(for: actual.id)
            else {
                return false
            }
            let typeParamMapping = makeOwnerTypeParameterMapping(
                expect: expect,
                actual: actual,
                symbols: symbols,
                types: types
            )
            guard expect.flags.contains(.mutable) == actual.flags.contains(.mutable)
                && expectActualOptionalTypeMatch(
                    symbols.extensionPropertyReceiverType(for: expect.id),
                    symbols.extensionPropertyReceiverType(for: actual.id),
                    typeParamMapping: typeParamMapping,
                    symbols: symbols,
                    types: types
                )
            else {
                return false
            }
            if expectActualTypesMatch(
                expectType,
                actualType,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            ) {
                return true
            }
            return allowDeferredInferredActualTypes
                && isDeferredInferredActualPropertyType(
                    actual,
                    propertiesByRange: sourceDeclarations.propertiesByRange,
                    symbols: symbols,
                    types: types
                )

        case .class, .interface, .object, .enumClass, .annotationClass:
            let expectTPs = types.nominalTypeParameterSymbols(for: expect.id)
            let actualTPs = types.nominalTypeParameterSymbols(for: actual.id)
            guard expectTPs.count == actualTPs.count else { return false }
            let typeParamMapping = Dictionary(uniqueKeysWithValues: zip(expectTPs, actualTPs))
            let expectVariances = types.nominalTypeParameterVariances(for: expect.id)
            let actualVariances = types.nominalTypeParameterVariances(for: actual.id)
            for (index, (eTP, aTP)) in zip(expectTPs, actualTPs).enumerated() {
                let eVar = index < expectVariances.count ? expectVariances[index] : TypeVariance.invariant
                let aVar = index < actualVariances.count ? actualVariances[index] : TypeVariance.invariant
                guard eVar == aVar else { return false }
                guard expectActualTypeListsMatch(
                    symbols.typeParameterUpperBounds(for: eTP),
                    symbols.typeParameterUpperBounds(for: aTP),
                    typeParamMapping: typeParamMapping,
                    symbols: symbols,
                    types: types
                ) else {
                    return false
                }
            }
            let expectSupertypes = symbols.directSupertypes(for: expect.id)
            let actualSupertypes = symbols.directSupertypes(for: actual.id)
            guard expect.kind == .class || expectSupertypes.count == actualSupertypes.count else {
                return false
            }

            for (index, expectSuper) in expectSupertypes.enumerated() {
                let actualSuper: SymbolID
                if expect.kind == .class {
                    guard let matchingActualSuper = actualSupertypes.first(where: { actualSuper in
                        expectActualNominalSymbolsMatch(expectSuper, actualSuper, symbols: symbols, types: types)
                    }) else {
                        return false
                    }
                    actualSuper = matchingActualSuper
                } else {
                    actualSuper = actualSupertypes[index]
                }

                guard expectActualNominalSymbolsMatch(expectSuper, actualSuper, symbols: symbols, types: types) else {
                    return false
                }
                let expectArgs = types.nominalSupertypeTypeArgs(for: expect.id, supertype: expectSuper)
                let actualArgs = types.nominalSupertypeTypeArgs(for: actual.id, supertype: actualSuper)
                guard expectActualTypeArgsMatch(
                    expectArgs,
                    actualArgs,
                    typeParamMapping: typeParamMapping,
                    symbols: symbols,
                    types: types
                ) else {
                    return false
                }
            }
            return expect.flags.contains(.valueType) == actual.flags.contains(.valueType)

        case .typeAlias:
            let expectTPs = symbols.typeAliasTypeParameters(for: expect.id)
            let actualTPs = symbols.typeAliasTypeParameters(for: actual.id)
            guard expectTPs.count == actualTPs.count else {
                return false
            }
            let typeParamMapping = Dictionary(uniqueKeysWithValues: zip(expectTPs, actualTPs))
            guard expectActualTypeBoundListsMatch(
                expectTPs.map { symbols.typeParameterUpperBounds(for: $0) },
                actualTPs.map { symbols.typeParameterUpperBounds(for: $0) },
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            ) else {
                return false
            }
            guard let expectUnderlying = symbols.typeAliasUnderlyingType(for: expect.id),
                  let actualUnderlying = symbols.typeAliasUnderlyingType(for: actual.id)
            else {
                return false
            }
            return expectActualTypesMatch(
                expectUnderlying,
                actualUnderlying,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            )

        case .package:
            return true

        case .typeParameter:
            return false

        case .backingField, .valueParameter, .local, .label:
            return false
        }
    }

    private func expectActualFunctionSignaturesMatch(
        expectSig: FunctionSignature,
        expectSymbol: SemanticSymbol,
        actualSig: FunctionSignature,
        actualSymbol: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        deferActualReturnType: Bool = false
    ) -> Bool {
        guard expectSig.parameterTypes.count == actualSig.parameterTypes.count,
              expectSig.isSuspend == actualSig.isSuspend,
              expectSig.valueParameterIsVararg == actualSig.valueParameterIsVararg,
              expectSig.reifiedTypeParameterIndices == actualSig.reifiedTypeParameterIndices,
              expectSig.classTypeParameterCount == actualSig.classTypeParameterCount
        else {
            return false
        }

        var typeParamMapping = makeOwnerTypeParameterMapping(
            expect: expectSymbol,
            actual: actualSymbol,
            symbols: symbols,
            types: types
        )

        guard expectSig.typeParameterSymbols.count == actualSig.typeParameterSymbols.count else {
            return false
        }
        for (expectTP, actualTP) in zip(expectSig.typeParameterSymbols, actualSig.typeParameterSymbols) {
            typeParamMapping[expectTP] = actualTP
        }

        guard expectActualOptionalTypeListsMatch(
            expectSig.typeParameterUpperBounds,
            actualSig.typeParameterUpperBounds,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        ), expectActualTypeBoundListsMatch(
            expectSig.typeParameterUpperBoundsList,
            actualSig.typeParameterUpperBoundsList,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        ) else {
            return false
        }

        guard expectActualOptionalTypeMatch(
            expectSig.receiverType,
            actualSig.receiverType,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        ), expectActualTypeListsMatch(
            expectSig.parameterTypes,
            actualSig.parameterTypes,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        ) else {
            return false
        }

        return deferActualReturnType || expectActualTypesMatch(
            expectSig.returnType,
            actualSig.returnType,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        )
    }

    private func isDeferredInferredTypePair(
        expect: SemanticSymbol,
        actual: SemanticSymbol,
        sourceDeclarations: ExpectActualSourceDeclarations,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        switch expect.kind {
        case .property, .field:
            return isDeferredInferredActualPropertyType(
                actual,
                propertiesByRange: sourceDeclarations.propertiesByRange,
                symbols: symbols,
                types: types
            )
        case .function, .constructor:
            guard let actualSig = symbols.functionSignature(for: actual.id) else {
                return false
            }
            return isDeferredInferredActualReturnType(
                actual,
                actualSig: actualSig,
                functionsByRange: sourceDeclarations.functionsByRange,
                types: types
            )
        default:
            return false
        }
    }

    private func isDeferredInferredActualPropertyType(
        _ actual: SemanticSymbol,
        propertiesByRange: [SourceRange: [PropertyDecl]],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        guard symbols.propertyType(for: actual.id) == types.nullableAnyType,
              let declSite = actual.declSite,
              let declaration = propertiesByRange[declSite]?.first(where: {
                  $0.name == actual.name
              }),
              declaration.type == nil
        else {
            return false
        }
        return true
    }

    private func isDeferredInferredActualReturnType(
        _ actual: SemanticSymbol,
        actualSig: FunctionSignature,
        functionsByRange: [SourceRange: [FunDecl]],
        types: TypeSystem
    ) -> Bool {
        guard actualSig.returnType == types.anyType,
              let declaration = functionDeclaration(
                  for: actual,
                  in: functionsByRange
              ),
              declaration.returnType == nil,
              case .expr = declaration.body
        else {
            return false
        }
        return true
    }

    private func makeOwnerTypeParameterMapping(
        expect: SemanticSymbol,
        actual: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> [SymbolID: SymbolID] {
        guard let expectOwner = symbols.parentSymbol(for: expect.id),
              let actualOwner = symbols.parentSymbol(for: actual.id),
              expectActualNominalSymbolsMatch(expectOwner, actualOwner, symbols: symbols, types: types)
        else {
            return [:]
        }

        let expectParams = types.nominalTypeParameterSymbols(for: expectOwner)
        let actualParams = types.nominalTypeParameterSymbols(for: actualOwner)
        guard expectParams.count == actualParams.count else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: zip(expectParams, actualParams))
    }

    private func expectActualTypeListsMatch(
        _ expectTypes: [TypeID],
        _ actualTypes: [TypeID],
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        guard expectTypes.count == actualTypes.count else {
            return false
        }
        for (expectType, actualType) in zip(expectTypes, actualTypes) {
            guard expectActualTypesMatch(
                expectType,
                actualType,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            ) else {
                return false
            }
        }
        return true
    }

    private func expectActualTypeBoundListsMatch(
        _ expectBounds: [[TypeID]],
        _ actualBounds: [[TypeID]],
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        guard expectBounds.count == actualBounds.count else {
            return false
        }
        for (expectList, actualList) in zip(expectBounds, actualBounds) {
            guard expectActualTypeListsMatch(
                expectList,
                actualList,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            ) else {
                return false
            }
        }
        return true
    }

    private func expectActualOptionalTypeListsMatch(
        _ expectTypes: [TypeID?],
        _ actualTypes: [TypeID?],
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        guard expectTypes.count == actualTypes.count else {
            return false
        }
        for (expectType, actualType) in zip(expectTypes, actualTypes) {
            guard expectActualOptionalTypeMatch(
                expectType,
                actualType,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            ) else {
                return false
            }
        }
        return true
    }

    private func expectActualOptionalTypeMatch(
        _ expectType: TypeID?,
        _ actualType: TypeID?,
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        switch (expectType, actualType) {
        case (.none, .none):
            true
        case let (.some(expectType), .some(actualType)):
            expectActualTypesMatch(
                expectType,
                actualType,
                typeParamMapping: typeParamMapping,
                symbols: symbols,
                types: types
            )
        default:
            false
        }
    }

    private func expectActualTypeArgsMatch(
        _ expectArgs: [TypeArg],
        _ actualArgs: [TypeArg],
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        var expectShape = ExpectActualTypeShapeBuffer()
        var actualShape = ExpectActualTypeShapeBuffer()
        let expectRoot = expectShape.appendTypeArguments(expectArgs, types: types)
        let actualRoot = actualShape.appendTypeArguments(actualArgs, types: types)
        return expectActualEncodedTypeShapesMatch(
            expectShape: expectShape,
            expectRoot: expectRoot,
            actualShape: actualShape,
            actualRoot: actualRoot,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        )
    }

    private func expectActualTypesMatch(
        _ expectType: TypeID,
        _ actualType: TypeID,
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        var expectShape = ExpectActualTypeShapeBuffer()
        var actualShape = ExpectActualTypeShapeBuffer()
        let expectRoot = expectShape.append(expectType, types: types)
        let actualRoot = actualShape.append(actualType, types: types)
        return expectActualEncodedTypeShapesMatch(
            expectShape: expectShape,
            expectRoot: expectRoot,
            actualShape: actualShape,
            actualRoot: actualRoot,
            typeParamMapping: typeParamMapping,
            symbols: symbols,
            types: types
        )
    }

    private func expectActualEncodedTypeShapesMatch(
        expectShape: ExpectActualTypeShapeBuffer,
        expectRoot: Int,
        actualShape: ExpectActualTypeShapeBuffer,
        actualRoot: Int,
        typeParamMapping: [SymbolID: SymbolID],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        let expectedSymbols = expectShape.nominalSymbols.sorted { $0.rawValue < $1.rawValue }
        let actualSymbols = actualShape.nominalSymbols.sorted { $0.rawValue < $1.rawValue }
        var nominalPairs: [(SymbolID, SymbolID)] = []
        for expectSymbol in expectedSymbols {
            for actualSymbol in actualSymbols where expectActualNominalSymbolsMatch(
                expectSymbol,
                actualSymbol,
                symbols: symbols,
                types: types
            ) {
                nominalPairs.append((expectSymbol, actualSymbol))
            }
        }

        let typeParameterPairs = typeParamMapping.sorted { $0.key.rawValue < $1.key.rawValue }
        var words: [UInt64] = [
            UInt64(expectShape.nodes.count / ExpectActualTypeShapeBuffer.nodeWidth),
            UInt64(expectShape.edges.count / 2),
            UInt64(actualShape.nodes.count / ExpectActualTypeShapeBuffer.nodeWidth),
            UInt64(actualShape.edges.count / 2),
            UInt64(typeParameterPairs.count),
            UInt64(nominalPairs.count),
            UInt64(expectRoot),
            UInt64(actualRoot),
        ]
        words.append(contentsOf: expectShape.nodes)
        words.append(contentsOf: expectShape.edges)
        words.append(contentsOf: actualShape.nodes)
        words.append(contentsOf: actualShape.edges)
        for (expectParameter, actualParameter) in typeParameterPairs {
            words.append(ExpectActualTypeShapeBuffer.symbolKey(expectParameter))
            words.append(ExpectActualTypeShapeBuffer.symbolKey(actualParameter))
        }
        for (expectSymbol, actualSymbol) in nominalPairs {
            words.append(ExpectActualTypeShapeBuffer.symbolKey(expectSymbol))
            words.append(ExpectActualTypeShapeBuffer.symbolKey(actualSymbol))
        }
        return LeanParser.matchExpectActualTypeShape(words: words)
    }

    private func expectActualNominalSymbolsMatch(
        _ expectSymbolID: SymbolID,
        _ actualSymbolID: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> Bool {
        guard let expectSymbol = symbols.symbol(expectSymbolID),
              let actualSymbol = symbols.symbol(actualSymbolID)
        else {
            return false
        }
        if expectSymbol.kind == actualSymbol.kind && expectSymbol.fqName == actualSymbol.fqName {
            return true
        }
        guard expectSymbol.kind == .class,
              let actualAliasID = symbols.actualSymbol(for: expectSymbolID),
              let actualAlias = symbols.symbol(actualAliasID),
              actualAlias.kind == .typeAlias,
              actualAlias.id == actualSymbolID
                  || actualTypeAliasTargetClassSymbol(for: actualAlias, symbols: symbols, types: types) == actualSymbolID
        else {
            return false
        }
        return true
    }
}
