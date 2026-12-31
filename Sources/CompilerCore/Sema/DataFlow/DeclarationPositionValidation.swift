enum AnnotationMemberTypeNodeKind: UInt8 {
    case primitive = 0
    case string
    case kClass
    case enumClass
    case annotationClass
    case `class`
    case interface
    case other
    case star
}

extension DataFlowSemaPhase {
    func validateDeclarationPositions(
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner,
        sourceManager: SourceManager,
        expectActualCandidates: ExpectActualCandidates,
        fullValueClassesEnabled: Bool = false
    ) {
        let symbolToDecl = Dictionary(
            bindings.declSymbols.map { ($0.value, $0.key) },
            uniquingKeysWith: { first, _ in first }
        )
        for file in ast.sortedFiles {
            if sourceManager.origin(of: file.fileID)?.isBundledStdlib == true {
                continue
            }
            var jvmInlineAnnotationNames: Set<String> = ["JvmInline", "kotlin.jvm.JvmInline"]
            for importDecl in file.imports where !importDecl.isWildcard
                && importDecl.path.map(interner.resolve).joined(separator: ".") == "kotlin.jvm.JvmInline"
            {
                jvmInlineAnnotationNames.insert(interner.resolve(importDecl.alias ?? importDecl.path.last!))
            }
            let validator = DeclarationPositionValidator(
                astArena: ast.arena,
                interner: interner,
                diagnostics: diagnostics,
                fullValueClassesEnabled: fullValueClassesEnabled,
                jvmInlineAnnotationNames: jvmInlineAnnotationNames,
                inheritedPropertyVisibility: { declID in
                    self.inheritedPropertyVisibility(
                        forPropertyDecl: declID,
                        ast: ast, symbols: symbols, bindings: bindings,
                        symbolToDecl: symbolToDecl
                    )
                }
            )
            for declID in file.topLevelDecls {
                validator.validate(declID: declID, site: .file)
                validateSemanticDeclRules(
                    declID: declID,
                    ownerPath: file.packageFQName,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    types: types,
                    diagnostics: diagnostics,
                    interner: interner
                )
            }
        }
        validateOrphanActualDeclarations(
            candidates: expectActualCandidates,
            arena: ast.arena,
            symbolToDecl: symbolToDecl,
            symbols: symbols,
            diagnostics: diagnostics,
            sourceManager: sourceManager
        )
    }

    private func inheritedPropertyVisibility(
        forPropertyDecl declID: DeclID,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        symbolToDecl: [SymbolID: DeclID]
    ) -> Visibility? {
        guard let symbolID = bindings.declSymbols[declID] else { return nil }
        return LeanParser.inheritedPropertyVisibility(of: symbolID, symbols: symbols) { id in
            guard let declID = symbolToDecl[id],
                  case let .propertyDecl(property)? = ast.arena.decl(declID)
            else { return nil }
            return property
        }
    }

    private func validateSemanticDeclRules(
        declID: DeclID,
        ownerPath: [InternedString],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }
        switch decl {
        case .classDecl(let classDecl):
            let declPath = ownerPath + [classDecl.name]
            if classDecl.modifiers.contains(.enumModifier) {
                validateEnumSupertypes(
                    classDecl, ownerPath: ownerPath, file: file,
                    ast: ast, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
            if classDecl.modifiers.contains(.annotationClass) {
                validateAnnotationParameterTypes(
                    classDecl, ownerPath: declPath, file: file,
                    ast: ast, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
            for member in classDecl.memberFunctions + classDecl.memberProperties
                + classDecl.nestedClasses + classDecl.nestedObjects
                + (classDecl.companionObject.map { [$0] } ?? [])
            {
                validateSemanticDeclRules(
                    declID: member, ownerPath: declPath, file: file,
                    ast: ast, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
            for entry in classDecl.enumEntries {
                for member in entry.memberFunctions + entry.memberProperties {
                    validateSemanticDeclRules(
                        declID: member, ownerPath: declPath, file: file,
                        ast: ast, symbols: symbols, types: types,
                        diagnostics: diagnostics, interner: interner
                    )
                }
                for member in entry.nestedClasses {
                    validateSemanticDeclRules(
                        declID: member, ownerPath: declPath + [entry.name], file: file,
                        ast: ast, symbols: symbols, types: types,
                        diagnostics: diagnostics, interner: interner
                    )
                }
            }
        case .interfaceDecl(let interfaceDecl):
            let declPath = ownerPath + [interfaceDecl.name]
            validateInterfaceSupertypes(
                interfaceDecl, ownerPath: ownerPath, file: file,
                ast: ast, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner
            )
            for member in interfaceDecl.memberFunctions + interfaceDecl.memberProperties
                + interfaceDecl.nestedClasses + interfaceDecl.nestedObjects
                + (interfaceDecl.companionObject.map { [$0] } ?? [])
            {
                validateSemanticDeclRules(
                    declID: member, ownerPath: declPath, file: file,
                    ast: ast, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
        case .objectDecl(let objectDecl):
            let declPath = ownerPath + [objectDecl.name]
            for member in objectDecl.memberFunctions + objectDecl.memberProperties
                + objectDecl.nestedClasses + objectDecl.nestedObjects
            {
                validateSemanticDeclRules(
                    declID: member, ownerPath: declPath, file: file,
                    ast: ast, symbols: symbols, types: types,
                    diagnostics: diagnostics, interner: interner
                )
            }
        case .funDecl, .propertyDecl, .typeAliasDecl, .enumEntryDecl:
            break
        }
    }

    private func validateEnumSupertypes(
        _ enumDecl: ClassDecl,
        ownerPath: [InternedString],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner
    ) {
        let candidates = resolvedSupertypeCandidates(
            enumDecl.superTypeEntries,
            fallbackRange: enumDecl.range,
            ownerPath: ownerPath,
            file: file,
            ast: ast,
            symbols: symbols,
            types: types,
            interner: interner
        )
        emitSupertypeDiagnosticPlan(
            declarationKind: .enumClass,
            candidates: candidates,
            diagnostics: diagnostics
        )
    }

    private func validateInterfaceSupertypes(
        _ interfaceDecl: InterfaceDecl,
        ownerPath: [InternedString],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner
    ) {
        let candidates = resolvedSupertypeCandidates(
            interfaceDecl.superTypeEntries,
            fallbackRange: interfaceDecl.range,
            ownerPath: ownerPath,
            file: file,
            ast: ast,
            symbols: symbols,
            types: types,
            interner: interner
        )
        emitSupertypeDiagnosticPlan(
            declarationKind: .interface,
            candidates: candidates,
            diagnostics: diagnostics
        )
    }

    private func resolvedSupertypeCandidates(
        _ entries: [SuperTypeEntry],
        fallbackRange: SourceRange,
        ownerPath: [InternedString],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> [ResolvedSupertypeValidationCandidate] {
        entries.map { entry in
            let symbolKind: SymbolKind?
            if let resolved = resolveTypeRef(
                entry.typeRef,
                ast: ast,
                symbols: symbols,
                types: types,
                interner: interner,
                relativeOwnerFQName: ownerPath,
                currentPackageFQName: file.packageFQName,
                imports: file.imports
            ),
                case .classType(let classType) = types.kind(of: resolved),
                let symbol = symbols.symbol(classType.classSymbol)
            {
                symbolKind = symbol.kind
            } else {
                symbolKind = nil
            }
            return ResolvedSupertypeValidationCandidate(
                encodedSymbolKind: encodedSupertypeKind(symbolKind),
                range: entry.range ?? fallbackRange
            )
        }
    }

    private func encodedSupertypeKind(_ kind: SymbolKind?) -> UInt8 {
        guard let kind else { return 4 }
        return switch kind {
        case .class: 0
        case .interface: 1
        case .object: 2
        case .enumClass: 3
        default: 4
        }
    }

    private func emitSupertypeDiagnosticPlan(
        declarationKind: SupertypeValidationDeclarationKind,
        candidates: [ResolvedSupertypeValidationCandidate],
        diagnostics: DiagnosticEngine?
    ) {
        let result = requireLeanResult(LeanParser.runScan(
            ResolvedSupertypeDiagnosticsInput(
                bytes: encodeSupertypeCandidates(candidates),
                declarationKind: UInt64(declarationKind.rawValue),
                candidateCount: UInt64(candidates.count)
            ),
            capacityBoost: candidates.count * 4
        ))
        precondition(
            result.valid && result.words.count == Int(result.diagnosticCount) * 4,
            "Lean supertype diagnostic plan is malformed"
        )

        let diagnostic: (code: String, message: String) = switch declarationKind {
        case .enumClass: ("KSWIFTK-SEMA-0405", "enum classes cannot extend classes.")
        case .interface: ("KSWIFTK-SEMA-0438", "an interface cannot extend a class.")
        }
        let expectedKind: UInt64 = declarationKind == .enumClass ? 1 : 2
        var previousIndex: Int?
        for base in stride(from: 0, to: result.words.count, by: 4) {
            guard let index = Int(exactly: result.words[base]),
                  candidates.indices.contains(index),
                  previousIndex.map({ index > $0 }) ?? true,
                  result.words[base + 1] == expectedKind,
                  result.words[base + 2] == UInt64(candidates[index].range.start.offset),
                  result.words[base + 3] == UInt64(candidates[index].range.end.offset)
            else {
                preconditionFailure("Lean supertype diagnostic plan has an invalid entry at \(base / 4)")
            }
            diagnostics?.error(diagnostic.code, diagnostic.message, range: candidates[index].range)
            previousIndex = index
        }
    }

    private func encodeSupertypeCandidates(_ candidates: [ResolvedSupertypeValidationCandidate]) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(candidates.count * 17)
        for candidate in candidates {
            let range = candidate.range
            precondition(
                range.start.file == range.end.file && range.start.offset >= 0 && range.start.offset <= range.end.offset,
                "supertype entry range is not a forward range in one file"
            )
            bytes.append(candidate.encodedSymbolKind)
            appendSupertypeWord(UInt64(range.start.offset), to: &bytes)
            appendSupertypeWord(UInt64(range.end.offset), to: &bytes)
        }
        return bytes
    }

    private func appendSupertypeWord(_ value: UInt64, to bytes: inout [UInt8]) {
        for byteIndex in 0 ..< 8 {
            bytes.append(UInt8(truncatingIfNeeded: value >> (byteIndex * 8)))
        }
    }

    private func validateAnnotationParameterTypes(
        _ annotationDecl: ClassDecl,
        ownerPath: [InternedString],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner
    ) {
        for param in annotationDecl.primaryConstructorParams {
            guard param.isProperty, !param.isMutableProperty,
                  let typeRefID = param.type,
                  let resolved = resolveTypeRef(
                      typeRefID,
                      ast: ast,
                      symbols: symbols,
                      types: types,
                      interner: interner,
                      relativeOwnerFQName: ownerPath,
                      currentPackageFQName: file.packageFQName,
                      imports: file.imports
                  ),
                  resolved != types.errorType
            else {
                continue
            }
            if !isLegalAnnotationMemberType(resolved, symbols: symbols, types: types, interner: interner) {
                diagnostics?.error(
                    "KSWIFTK-SEMA-0411",
                    "invalid type of annotation member.",
                    range: annotationDecl.range
                )
            }
        }
    }

    private func isLegalAnnotationMemberType(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        isLegalAnnotationMemberTypeWithLean(
            type, symbols: symbols, types: types, interner: interner
        )
    }

    private typealias AnnotationTypeNode = (
        kind: UInt8, nullability: UInt8, projection: UInt8, parent: Int,
        fqOffset: Int, fqLength: Int
    )

    private func isLegalAnnotationMemberTypeWithLean(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        var nodes: [AnnotationTypeNode] = []
        var stringBytes: [UInt8] = []
        guard appendAnnotationTypeNode(
            type, projection: 0, parent: 65535,
            symbols: symbols, types: types, interner: interner,
            nodes: &nodes, stringBytes: &stringBytes, depth: 0
        ), nodes.count < 65536 else {
            preconditionFailure("Annotation member type is too large for the Lean encoding")
        }

        var bytes: [UInt8] = []
        let stringBase = nodes.count * 9
        guard stringBase + stringBytes.count < 65536 else {
            preconditionFailure("Annotation member type names are too large for the Lean encoding")
        }
        for node in nodes {
            bytes.append(node.kind)
            bytes.append(node.nullability)
            bytes.append(node.projection)
            appendUInt16LE(node.parent, to: &bytes)
            appendUInt16LE(node.fqOffset + stringBase, to: &bytes)
            appendUInt16LE(node.fqLength, to: &bytes)
        }
        bytes.append(contentsOf: stringBytes)
        return requireLeanResult(LeanParser.annotationMemberType(bytes: bytes, nodeCount: nodes.count))
    }

    private func appendUInt16LE(_ value: Int, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xff))
        bytes.append(UInt8((value >> 8) & 0xff))
    }

    private func appendAnnotationTypeNode(
        _ type: TypeID,
        projection: UInt8,
        parent: Int,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        nodes: inout [AnnotationTypeNode],
        stringBytes: inout [UInt8],
        depth: Int
    ) -> Bool {
        guard depth < 128, nodes.count < 65534 else { return false }
        let index = nodes.count
        var kind = AnnotationMemberTypeNodeKind.other.transportOrdinal
        var nullability: UInt8 = 0
        var fqName = ""
        var arguments: [TypeArg] = []
        switch types.kind(of: type) {
        case let .primitive(_, typeNullability):
            kind = AnnotationMemberTypeNodeKind.primitive.transportOrdinal
            nullability = typeNullability.transportOrdinal
        case let .stringStruct(typeNullability):
            kind = AnnotationMemberTypeNodeKind.string.transportOrdinal
            nullability = typeNullability.transportOrdinal
        case let .kClassType(kClass):
            kind = AnnotationMemberTypeNodeKind.kClass.transportOrdinal
            nullability = kClass.nullability.transportOrdinal
        case let .classType(classType):
            nullability = classType.nullability.transportOrdinal
            guard let symbol = symbols.symbol(classType.classSymbol) else { return false }
            fqName = symbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
            let nodeKind: AnnotationMemberTypeNodeKind = switch symbol.kind {
            case .enumClass: .enumClass
            case .annotationClass: .annotationClass
            case .class: .class
            case .interface: .interface
            default: .other
            }
            kind = nodeKind.transportOrdinal
            arguments = classType.args
        default:
            kind = AnnotationMemberTypeNodeKind.other.transportOrdinal
        }

        let fqBytes = Array(fqName.utf8)
        guard stringBytes.count + fqBytes.count < 65536, fqBytes.count < 65536 else { return false }
        let fqOffset = stringBytes.count
        stringBytes.append(contentsOf: fqBytes)
        nodes.append((kind, nullability, projection, parent, fqOffset, fqBytes.count))
        for argument in arguments {
            switch argument {
            case let .invariant(element):
                guard appendAnnotationTypeNode(element, projection: 1, parent: index, symbols: symbols, types: types, interner: interner, nodes: &nodes, stringBytes: &stringBytes, depth: depth + 1) else { return false }
            case let .out(element):
                guard appendAnnotationTypeNode(element, projection: 2, parent: index, symbols: symbols, types: types, interner: interner, nodes: &nodes, stringBytes: &stringBytes, depth: depth + 1) else { return false }
            case let .in(element):
                guard appendAnnotationTypeNode(element, projection: 3, parent: index, symbols: symbols, types: types, interner: interner, nodes: &nodes, stringBytes: &stringBytes, depth: depth + 1) else { return false }
            case .star:
                guard appendStarAnnotationTypeNode(projection: 4, parent: index, nodes: &nodes) else { return false }
            }
        }
        return true
    }

    private func appendStarAnnotationTypeNode(
        projection: UInt8,
        parent: Int,
        nodes: inout [AnnotationTypeNode]
    ) -> Bool {
        guard nodes.count < 65534 else { return false }
        nodes.append((AnnotationMemberTypeNodeKind.star.transportOrdinal, 0, projection, parent, 0, 0))
        return true
    }

    /// JVM rejects `actual` declarations without a matching `expect`, and
    /// KSwiftK's expect/actual pairing check only inspects `expect` symbols.
    private func validateOrphanActualDeclarations(
        candidates: ExpectActualCandidates,
        arena: ASTArena,
        symbolToDecl: [SymbolID: DeclID],
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine?,
        sourceManager: SourceManager
    ) {
        guard let diagnostics, !candidates.actuals.isEmpty else { return }
        let expectNames = Set(candidates.expects.map(\.fqName))
        let actuals = candidates.actuals.filter { symbol in
            guard symbol.kind == .property,
                  let id = symbolToDecl[symbol.id],
                  case let .propertyDecl(property)? = arena.decl(id)
            else { return true }
            return !property.isSynthesizedPrimaryConstructorProperty
        }
        let facts: [LeanParser.OrphanActualFacts] = actuals.map { symbol in
            guard let declSite = symbol.declSite else { return [] }
            if sourceManager.origin(of: declSite.start.file)?.isBundledStdlib == true {
                return [.hasDeclarationSite, .bundledStdlib]
            }
            var facts: LeanParser.OrphanActualFacts = [.hasDeclarationSite]
            if let parentID = symbols.parentSymbol(for: symbol.id),
               symbols.symbol(parentID)?.flags.contains(.actualDeclaration) == true
            {
                facts.insert(.actualParent)
            }
            if expectNames.contains(symbol.fqName) {
                facts.insert(.sameNameExpect)
            }
            return facts
        }
        for index in LeanParser.orphanActualDiagnosticIndices(facts) {
            diagnostics.error(
                "KSWIFTK-SEMA-0410",
                "actual declaration has no corresponding expected declaration.",
                range: actuals[index].declSite
            )
        }
    }
}

private enum SupertypeValidationDeclarationKind: UInt8 {
    case enumClass = 0
    case interface = 1
}

private struct ResolvedSupertypeValidationCandidate {
    let encodedSymbolKind: UInt8
    let range: SourceRange
}
