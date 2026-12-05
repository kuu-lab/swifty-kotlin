
extension DataFlowSemaPhase {
    func validateDeclarationPositions(
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine?,
        interner: StringInterner,
        sourceManager: SourceManager,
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
        guard let symbolID = bindings.declSymbols[declID],
              let symbol = symbols.symbol(symbolID),
              symbol.kind == .property,
              let ownerID = symbols.parentSymbol(for: symbolID),
              let baseID = nearestOverriddenProperty(named: symbol.name, owner: ownerID, symbols: symbols)
        else {
            return nil
        }
        return effectivePropertyVisibility(
            of: baseID,
            visited: [symbolID],
            ast: ast, symbols: symbols, symbolToDecl: symbolToDecl
        )
    }

    private func effectivePropertyVisibility(
        of symbolID: SymbolID,
        visited: Set<SymbolID>,
        ast: ASTModule,
        symbols: SymbolTable,
        symbolToDecl: [SymbolID: DeclID]
    ) -> Visibility? {
        guard let symbol = symbols.symbol(symbolID) else {
            return nil
        }
        guard let declID = symbolToDecl[symbolID],
              let decl = ast.arena.decl(declID),
              case let .propertyDecl(propertyDecl) = decl
        else {
            return symbol.visibility
        }
        guard propertyDecl.modifiers.contains(.override),
              propertyDecl.modifiers.isDisjoint(with: [.private, .internal, .protected, .public])
        else {
            return Visibility(modifiers: propertyDecl.modifiers)
        }
        guard let ownerID = symbols.parentSymbol(for: symbolID),
              let baseID = nearestOverriddenProperty(named: propertyDecl.name, owner: ownerID, symbols: symbols),
              !visited.contains(baseID)
        else {
            return nil
        }
        return effectivePropertyVisibility(
            of: baseID,
            visited: visited.union([baseID]),
            ast: ast, symbols: symbols, symbolToDecl: symbolToDecl
        )
    }

    private func nearestOverriddenProperty(
        named name: InternedString,
        owner ownerID: SymbolID,
        symbols: SymbolTable
    ) -> SymbolID? {
        var visited: Set<SymbolID> = [ownerID]
        var stack = Array(symbols.directSupertypes(for: ownerID).reversed())
        while let current = stack.popLast() {
            guard visited.insert(current).inserted else { continue }
            guard symbols.symbol(current) != nil else { continue }
            if let match = symbols.declaredChildren(of: current).first(where: { childID in
                guard let child = symbols.symbol(childID) else { return false }
                return child.kind == .property && child.name == name && child.visibility != .private
            }) {
                return match
            }
            stack.append(contentsOf: symbols.directSupertypes(for: current).reversed())
        }
        return nil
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
                    classDecl, ownerPath: ownerPath, file: file,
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
        if emitSupertypeDiagnosticPlan(
            declarationKind: .enumClass,
            candidates: candidates,
            diagnostics: diagnostics
        ) {
            return
        }
        for candidate in candidates where candidate.resolvedSymbolKind == .class
            || candidate.resolvedSymbolKind == .enumClass
        {
            diagnostics?.error(
                "KSWIFTK-SEMA-0405",
                "enum classes cannot extend classes.",
                range: candidate.range
            )
        }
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
        if emitSupertypeDiagnosticPlan(
            declarationKind: .interface,
            candidates: candidates,
            diagnostics: diagnostics
        ) {
            return
        }
        for candidate in candidates where candidate.resolvedSymbolKind == .class
            || candidate.resolvedSymbolKind == .enumClass
            || candidate.resolvedSymbolKind == .object
        {
            diagnostics?.error(
                "KSWIFTK-SEMA-0438",
                "an interface cannot extend a class.",
                range: candidate.range
            )
        }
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
                resolvedSymbolKind: symbolKind,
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
    ) -> Bool {
        guard let bytes = encodeSupertypeCandidates(candidates),
              let plan = LeanParser.resolvedSupertypeDiagnostics(
                  declarationKind: declarationKind.rawValue,
                  bytes: bytes,
                  candidateCount: candidates.count
              )
        else {
            return false
        }

        for event in plan {
            guard candidates.indices.contains(event.candidateIndex) else { return false }
            let candidate = candidates[event.candidateIndex]
            let expectedKind: UInt8 = declarationKind == .enumClass ? 1 : 2
            guard event.diagnosticKind == expectedKind,
                  candidate.range.start.file == candidate.range.end.file,
                  event.rangeStart == candidate.range.start.offset,
                  event.rangeEnd == candidate.range.end.offset
            else {
                return false
            }
        }

        let diagnostic: (code: String, message: String) = switch declarationKind {
        case .enumClass: ("KSWIFTK-SEMA-0405", "enum classes cannot extend classes.")
        case .interface: ("KSWIFTK-SEMA-0438", "an interface cannot extend a class.")
        }
        for event in plan {
            let candidate = candidates[event.candidateIndex]
            let range = SourceRange(
                start: SourceLocation(file: candidate.range.start.file, offset: event.rangeStart),
                end: SourceLocation(file: candidate.range.end.file, offset: event.rangeEnd)
            )
            diagnostics?.error(diagnostic.code, diagnostic.message, range: range)
        }
        return true
    }

    private func encodeSupertypeCandidates(_ candidates: [ResolvedSupertypeValidationCandidate]) -> [UInt8]? {
        guard candidates.count <= 4_096 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(candidates.count * 17)
        for candidate in candidates {
            guard candidate.range.start.file == candidate.range.end.file,
                  let start = UInt64(exactly: candidate.range.start.offset),
                  let end = UInt64(exactly: candidate.range.end.offset),
                  start <= end
            else {
                return nil
            }
            bytes.append(candidate.encodedSymbolKind)
            appendSupertypeWord(start, to: &bytes)
            appendSupertypeWord(end, to: &bytes)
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
        if let leanResult = isLegalAnnotationMemberTypeWithLean(
            type, symbols: symbols, types: types, interner: interner
        ) {
            return leanResult
        }
        return isLegalAnnotationMemberTypeLegacy(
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
    ) -> Bool? {
        var nodes: [AnnotationTypeNode] = []
        var stringBytes: [UInt8] = []
        guard appendAnnotationTypeNode(
            type, projection: 0, parent: 65535,
            symbols: symbols, types: types, interner: interner,
            nodes: &nodes, stringBytes: &stringBytes, depth: 0
        ), nodes.count < 65536 else { return nil }

        var bytes: [UInt8] = []
        let stringBase = nodes.count * 9
        guard stringBase + stringBytes.count < 65536 else { return nil }
        for node in nodes {
            bytes.append(node.kind)
            bytes.append(node.nullability)
            bytes.append(node.projection)
            appendUInt16LE(node.parent, to: &bytes)
            appendUInt16LE(node.fqOffset + stringBase, to: &bytes)
            appendUInt16LE(node.fqLength, to: &bytes)
        }
        bytes.append(contentsOf: stringBytes)
        return LeanParser.annotationMemberType(bytes: bytes, nodeCount: nodes.count)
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
        var kind: UInt8 = 7
        var nullability: UInt8 = 0
        var fqName = ""
        var arguments: [TypeArg] = []
        switch types.kind(of: type) {
        case let .primitive(_, typeNullability):
            kind = 0
            nullability = nullabilityCode(typeNullability)
        case let .stringStruct(typeNullability):
            kind = 1
            nullability = nullabilityCode(typeNullability)
        case let .kClassType(kClass):
            kind = 2
            nullability = nullabilityCode(kClass.nullability)
        case let .classType(classType):
            nullability = nullabilityCode(classType.nullability)
            guard let symbol = symbols.symbol(classType.classSymbol) else { return false }
            fqName = symbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
            kind = switch symbol.kind {
            case .enumClass: 3
            case .annotationClass: 4
            case .class: 5
            case .interface: 6
            default: 7
            }
            arguments = classType.args
        default:
            kind = 7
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
        nodes.append((8, 0, projection, parent, 0, 0))
        return true
    }

    private func nullabilityCode(_ nullability: Nullability) -> UInt8 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    private func isLegalAnnotationMemberTypeLegacy(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> Bool {
        switch types.kind(of: type) {
        case .primitive(_, let nullability), .stringStruct(let nullability):
            return nullability == .nonNull
        case .kClassType:
            return true
        case .classType(let classType):
            guard classType.nullability == .nonNull,
                  let symbol = symbols.symbol(classType.classSymbol)
            else {
                return false
            }
            let segments = symbol.fqName.map { interner.resolve($0) }
            // `KClass` is an interface in the bundled stdlib, so match it by
            // fqName regardless of the nominal kind.
            if symbol.fqName == KnownCompilerNames(interner: interner).kotlinReflectKClassFQName {
                return true
            }
            switch symbol.kind {
            case .enumClass, .annotationClass:
                return true
            case .class:
                guard segments.count == 2, segments[0] == "kotlin" else {
                    return false
                }
                if segments[1] == "Array",
                   let firstArg = classType.args.first,
                   case .invariant(let element) = firstArg
                {
                    return isLegalAnnotationMemberTypeLegacy(
                        element, symbols: symbols, types: types, interner: interner
                    )
                }
                return Self.primitiveArrayTypeNames.contains(segments[1])
            default:
                return false
            }
        default:
            return false
        }
    }

    private static let primitiveArrayTypeNames: Set<String> = [
        "IntArray", "LongArray", "ShortArray", "ByteArray",
        "BooleanArray", "CharArray", "FloatArray", "DoubleArray",
        "UIntArray", "ULongArray", "UShortArray", "UByteArray",
    ]

    /// JVM rejects `actual` declarations without a matching `expect`, and
    /// KSwiftK's expect/actual pairing check only inspects `expect` symbols.
    private func validateOrphanActualDeclarations(
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine?,
        sourceManager: SourceManager
    ) {
        for symbol in symbols.allSymbols() {
            guard symbol.flags.contains(.actualDeclaration),
                  let declSite = symbol.declSite,
                  sourceManager.origin(of: declSite.start.file)?.isBundledStdlib != true
            else {
                continue
            }
            if let parentID = symbols.parentSymbol(for: symbol.id),
               symbols.symbol(parentID)?.flags.contains(.actualDeclaration) == true
            {
                continue
            }
            let hasExpectCounterpart = symbols.lookupAll(fqName: symbol.fqName).contains { candidateID in
                symbols.symbol(candidateID)?.flags.contains(.expectDeclaration) == true
            }
            if !hasExpectCounterpart {
                diagnostics?.error(
                    "KSWIFTK-SEMA-0410",
                    "actual declaration has no corresponding expected declaration.",
                    range: declSite
                )
            }
        }
    }
}

private enum SupertypeValidationDeclarationKind: UInt8 {
    case enumClass = 0
    case interface = 1
}

private struct ResolvedSupertypeValidationCandidate {
    let encodedSymbolKind: UInt8
    let resolvedSymbolKind: SymbolKind?
    let range: SourceRange
}
