import Foundation

extension DataFlowSemaPhase {
    func validateJsExportDeclarations(
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        globalOptInMarkerNames: [String]
    ) {
        var externalTypes: Set<SymbolID> = []
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                collectExternalTypeSymbols(
                    declID: declID,
                    ast: ast,
                    bindings: bindings,
                    into: &externalTypes
                )
            }
        }

        for file in ast.sortedFiles {
            for annotation in file.annotations {
                if let annotationSymbol = resolveAnnotationSymbol(
                    named: annotation.name,
                    in: file,
                    symbols: symbols,
                    interner: interner
                ), isJsExportAnnotationClass(annotationSymbol, symbols: symbols, interner: interner) {
                    validateExperimentalAnnotationOptIn(
                        for: annotation,
                        in: file,
                        scopeSymbol: nil,
                        range: file.range,
                        symbols: symbols,
                        bindings: bindings,
                        diagnostics: diagnostics,
                        interner: interner,
                        globalOptInMarkerNames: globalOptInMarkerNames
                    )
                }
                validateJsExportAnnotationArguments(
                    annotation,
                    in: file,
                    range: file.range,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner
                )
            }

            let exportsFileDeclarations = file.annotations.contains { annotation in
                guard let annotationSymbol = resolveAnnotationSymbol(
                    named: annotation.name,
                    in: file,
                    symbols: symbols,
                    interner: interner
                ) else {
                    return false
                }
                return isJsExportAnnotationClass(annotationSymbol, symbols: symbols, interner: interner)
            }

            for declID in file.topLevelDecls {
                validateJsExportDeclaration(
                    declID: declID,
                    file: file,
                    isTopLevel: true,
                    exportsFileDeclarations: exportsFileDeclarations,
                    ast: ast,
                    bindings: bindings,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }
        }
    }

    private func validateJsExportDeclaration(
        declID: DeclID,
        file: ASTFile,
        isTopLevel: Bool,
        exportsFileDeclarations: Bool,
        ast: ASTModule,
        bindings: BindingTable,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        globalOptInMarkerNames: [String]
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }

        for annotation in decl.annotations {
            if let annotationSymbol = resolveAnnotationSymbol(
                named: annotation.name,
                in: file,
                symbols: symbols,
                interner: interner
            ), isJsExportAnnotationClass(annotationSymbol, symbols: symbols, interner: interner) {
                validateExperimentalAnnotationOptIn(
                    for: annotation,
                    in: file,
                    scopeSymbol: bindings.declSymbols[declID],
                    range: jsExportAnnotationOwnerRange(for: decl),
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }
            validateJsExportAnnotationArguments(
                annotation,
                in: file,
                range: jsExportAnnotationOwnerRange(for: decl),
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner
            )
        }

        if let symbolID = bindings.declSymbols[declID] {
            let kind: JsExportDeclarationKind = switch decl {
            case .funDecl: .function
            case .propertyDecl: .property
            case .classDecl, .interfaceDecl, .objectDecl: .classLike
            case .typeAliasDecl, .enumEntryDecl: .other
            }
            let explicitlyExported = symbols.annotations(for: symbolID).contains {
                $0.annotationFQName == KnownCompilerAnnotation.jsExport.qualifiedName
            }
            let check = requireLeanResult(LeanParser.jsExportDeclarationCheck(
                kind: kind,
                site: .declaration(
                    isTopLevel: isTopLevel,
                    fileExported: exportsFileDeclarations,
                    explicitlyExported: explicitlyExported
                )
            ))
            if check != .none, let symbol = symbols.symbol(symbolID) {
                validateJsExportSymbol(
                    symbol,
                    check: check,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    diagnostics: diagnostics,
                    interner: interner
                )
            }
        }

        for childID in nestedJsExportDeclarationIDs(in: decl) {
            validateJsExportDeclaration(
                declID: childID,
                file: file,
                isTopLevel: false,
                exportsFileDeclarations: exportsFileDeclarations,
                ast: ast,
                bindings: bindings,
                symbols: symbols,
                types: types,
                externalTypes: externalTypes,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
        }
    }

    private func validateJsExportAnnotationArguments(
        _ annotation: AnnotationNode,
        in file: ASTFile,
        range: SourceRange?,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        guard !annotation.arguments.isEmpty,
              let annotationSymbol = resolveAnnotationSymbol(
                  named: annotation.name,
                  in: file,
                  symbols: symbols,
                  interner: interner
              ), let annotationFQName = symbols.symbol(annotationSymbol)?.fqName.map(interner.resolve).joined(separator: ".")
        else {
            return
        }

        let annotationName: String
        switch annotationFQName {
        case "kotlin.js.JsExport": annotationName = "JsExport"
        case "kotlin.js.ExperimentalJsExport": annotationName = "ExperimentalJsExport"
        default: return
        }

        diagnostics.error(
            "KSWIFTK-SEMA-JS-ANNOTATION-TOO-MANY-ARGUMENTS",
            "Annotation '@\(annotationName)' does not accept arguments.",
            range: range
        )
    }

    private func jsExportAnnotationOwnerRange(for decl: Decl) -> SourceRange {
        switch decl {
        case let .classDecl(value): value.range
        case let .interfaceDecl(value): value.range
        case let .objectDecl(value): value.range
        case let .funDecl(value): value.range
        case let .propertyDecl(value): value.range
        case let .typeAliasDecl(value): value.range
        case let .enumEntryDecl(value): value.range
        }
    }

    private func validateJsExportSymbol(
        _ symbol: SemanticSymbol,
        check: JsExportDeclarationCheck,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        switch check {
        case .none:
            break
        case .function:
            validateExportedFunction(
                symbol,
                symbols: symbols,
                types: types,
                externalTypes: externalTypes,
                diagnostics: diagnostics,
                interner: interner
            )
        case .property:
            if let propertyType = symbols.propertyType(for: symbol.id) {
                validateExportedType(
                    propertyType,
                    position: "property '\(interner.resolve(symbol.name))'",
                    allowUnit: false,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    diagnostics: diagnostics,
                    range: symbol.declSite,
                    interner: interner
                )
            }
        case .members:
            validateExportedClassMembers(
                of: symbol.id,
                symbols: symbols,
                types: types,
                externalTypes: externalTypes,
                diagnostics: diagnostics,
                interner: interner
            )
        case .constructorParameters:
            guard let signature = symbols.functionSignature(for: symbol.id) else {
                return
            }
            let name = interner.resolve(symbol.name)
            for (index, parameterType) in signature.parameterTypes.enumerated() {
                validateExportedType(
                    parameterType,
                    position: "constructor parameter \(index + 1) of '\(name)'",
                    allowUnit: false,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    diagnostics: diagnostics,
                    range: symbol.declSite,
                    interner: interner
                )
            }
        }
    }

    private func validateExportedClassMembers(
        of classSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        for memberID in symbols.children(of: classSymbol) {
            guard let member = symbols.symbol(memberID) else { continue }
            let kind: JsExportDeclarationKind = switch member.kind {
            case .constructor: .constructor
            case .function: .function
            case .property: .property
            case .class, .interface, .object, .enumClass, .annotationClass: .classLike
            default: .other
            }
            let check = requireLeanResult(LeanParser.jsExportDeclarationCheck(
                kind: kind, site: .member(visibility: member.visibility)
            ))
            validateJsExportSymbol(
                member,
                check: check,
                symbols: symbols,
                types: types,
                externalTypes: externalTypes,
                diagnostics: diagnostics,
                interner: interner
            )
        }
    }

    private func validateExportedFunction(
        _ symbol: SemanticSymbol,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        guard let signature = symbols.functionSignature(for: symbol.id) else {
            return
        }

        let symbolName = interner.resolve(symbol.name)
        let checks = requireLeanResult(LeanParser.jsExportFunctionChecks(isSuspend: signature.isSuspend))
        for check in checks {
            switch check {
            case .suspendDiagnostic:
                diagnostics.error(
                    "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION",
                    "Suspend function '\(symbolName)' cannot be exported to JavaScript.",
                    range: symbol.declSite
                )
            case .parameters:
                for (index, parameterType) in signature.parameterTypes.enumerated() {
                    validateExportedType(
                        parameterType,
                        position: "parameter \(index + 1) of '\(symbolName)'",
                        allowUnit: false,
                        symbols: symbols,
                        types: types,
                        externalTypes: externalTypes,
                        diagnostics: diagnostics,
                        range: symbol.declSite,
                        interner: interner
                    )
                }
            case .returnType:
                validateExportedType(
                    signature.returnType,
                    position: "return type of '\(symbolName)'",
                    allowUnit: true,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    diagnostics: diagnostics,
                    range: symbol.declSite,
                    interner: interner
                )
            }
        }
    }

    private func validateExportedType(
        _ type: TypeID,
        position: String,
        allowUnit: Bool,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        diagnostics: DiagnosticEngine,
        range: SourceRange?,
        interner: StringInterner
    ) {
        guard !isJavaScriptExportableType(
            type,
            allowUnit: allowUnit,
            symbols: symbols,
            types: types,
            externalTypes: externalTypes,
            interner: interner,
            visited: []
        ) else {
            return
        }
        diagnostics.warning(
            "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE",
            "The \(position) type '\(displayType(type, symbols: symbols, types: types, interner: interner))' is not exportable to JavaScript.",
            range: range
        )
    }

    private func isJavaScriptExportableType(
        _ type: TypeID,
        allowUnit: Bool,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        interner: StringInterner,
        visited: Set<TypeID>
    ) -> Bool {
        if let leanResult = isJavaScriptExportableTypeWithLean(
            type,
            allowUnit: allowUnit,
            symbols: symbols,
            types: types,
            externalTypes: externalTypes,
            interner: interner,
            visited: visited
        ) {
            return leanResult
        }
        return isJavaScriptExportableTypeLegacy(
            type,
            allowUnit: allowUnit,
            symbols: symbols,
            types: types,
            externalTypes: externalTypes,
            interner: interner,
            visited: visited
        )
    }

    private typealias JsExportTypeNode = (
        kind: UInt8, allowUnit: UInt8, childStart: Int, childCount: Int
    )
    private typealias JsExportChildSpec = (type: TypeID?, allowUnit: Bool)

    private func isJavaScriptExportableTypeWithLean(
        _ type: TypeID,
        allowUnit: Bool,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        interner: StringInterner,
        visited: Set<TypeID>
    ) -> Bool? {
        var nodes: [JsExportTypeNode] = []
        var edges: [Int] = []
        guard let rootIndex = appendJsExportTypeNode(
            type,
            allowUnit: allowUnit,
            symbols: symbols,
            types: types,
            externalTypes: externalTypes,
            interner: interner,
            visiting: visited,
            nodes: &nodes,
            edges: &edges,
            depth: 0
        ), rootIndex == nodes.count - 1 else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(nodes.count * 8 + edges.count * 2)
        for node in nodes {
            bytes.append(node.kind)
            bytes.append(node.allowUnit)
            appendJsExportUInt16LE(node.childStart, to: &bytes)
            appendJsExportUInt16LE(node.childCount, to: &bytes)
            bytes.append(0)
            bytes.append(0)
        }
        for edge in edges {
            appendJsExportUInt16LE(edge, to: &bytes)
        }
        return LeanParser.jsExportableType(bytes: bytes, nodeCount: nodes.count, edgeCount: edges.count)
    }

    private func appendJsExportTypeNode(
        _ type: TypeID,
        allowUnit: Bool,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        interner: StringInterner,
        visiting: Set<TypeID>,
        nodes: inout [JsExportTypeNode],
        edges: inout [Int],
        depth: Int
    ) -> Int? {
        guard depth < 512, nodes.count < 4096 else { return nil }
        if visiting.contains(type) {
            return appendJsExportLeafNode(kind: 17, nodes: &nodes)
        }
        var nestedVisiting = visiting
        nestedVisiting.insert(type)

        var kind: UInt8 = 4
        var childSpecs: [JsExportChildSpec] = []
        switch types.kind(of: type) {
        case .unit:
            kind = 0
        case .nullableUnit:
            kind = 1
        case .platformUnit:
            kind = 2
        case .nothing:
            kind = 3
        case .error:
            kind = 4
        case .kClassType:
            kind = 5
        case .intersection:
            kind = 6
        case .any:
            kind = 7
        case .stringStruct:
            kind = 8
        case .typeParam:
            kind = 9
        case let .primitive(primitive, _):
            switch primitive {
            case .boolean, .byte, .short, .int, .float, .double:
                kind = 10
            case .char, .long, .uint, .ulong, .ubyte, .ushort:
                kind = 11
            }
        case let .classType(classType):
            let fqn = symbols.symbol(classType.classSymbol)?.fqName.map(interner.resolve) ?? []
            let joinedName = fqn.joined(separator: ".")
            if ["kotlin.BooleanArray", "kotlin.ByteArray", "kotlin.ShortArray", "kotlin.IntArray",
                "kotlin.FloatArray", "kotlin.DoubleArray"].contains(joinedName)
            {
                kind = 12
            } else {
                let argumentChildren = jsExportTypeArgumentChildren(classType.args)
                if joinedName == "kotlin.Array" {
                    kind = 13
                    childSpecs = argumentChildren
                } else {
                    let isExported = symbols.annotations(for: classType.classSymbol).contains {
                        $0.annotationFQName == KnownCompilerAnnotation.jsExport.qualifiedName
                    }
                    if isExported || externalTypes.contains(classType.classSymbol) {
                        kind = 14
                        childSpecs = argumentChildren
                    } else {
                        kind = 15
                    }
                }
            }
        case let .functionType(functionType):
            kind = 16
            let inputTypes = functionType.contextReceivers
                + (functionType.receiver.map { [$0] } ?? [])
                + functionType.params
            childSpecs = inputTypes.map { (type: $0, allowUnit: false) }
            childSpecs.append((type: functionType.returnType, allowUnit: true))
        }

        var childIndexes: [Int] = []
        for childSpec in childSpecs {
            let childIndex: Int?
            if let childType = childSpec.type {
                childIndex = appendJsExportTypeNode(
                    childType,
                    allowUnit: childSpec.allowUnit,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    interner: interner,
                    visiting: nestedVisiting,
                    nodes: &nodes,
                    edges: &edges,
                    depth: depth + 1
                )
            } else {
                childIndex = appendJsExportLeafNode(kind: 18, nodes: &nodes)
            }
            guard let childIndex else { return nil }
            childIndexes.append(childIndex)
        }
        guard edges.count + childIndexes.count < 65536, childIndexes.count < 65536 else { return nil }
        let childStart = edges.count
        edges.append(contentsOf: childIndexes)
        nodes.append((kind, allowUnit ? 1 : 0, childStart, childIndexes.count))
        return nodes.count - 1
    }

    private func appendJsExportLeafNode(kind: UInt8, nodes: inout [JsExportTypeNode]) -> Int? {
        guard nodes.count < 4096 else { return nil }
        nodes.append((kind, 0, 0, 0))
        return nodes.count - 1
    }

    private func jsExportTypeArgumentChildren(_ arguments: [TypeArg]) -> [JsExportChildSpec] {
        arguments.map { argument in
            switch argument {
            case let .invariant(type), let .out(type), let .in(type):
                (type: type, allowUnit: false)
            case .star:
                (type: nil, allowUnit: false)
            }
        }
    }

    private func appendJsExportUInt16LE(_ value: Int, to bytes: inout [UInt8]) {
        bytes.append(UInt8(value & 0xff))
        bytes.append(UInt8((value >> 8) & 0xff))
    }

    private func isJavaScriptExportableTypeLegacy(
        _ type: TypeID,
        allowUnit: Bool,
        symbols: SymbolTable,
        types: TypeSystem,
        externalTypes: Set<SymbolID>,
        interner: StringInterner,
        visited: Set<TypeID>
    ) -> Bool {
        guard !visited.contains(type) else {
            return true
        }
        var nestedVisited = visited
        nestedVisited.insert(type)

        switch types.kind(of: type) {
        case .unit:
            return allowUnit
        case .nullableUnit, .platformUnit, .nothing, .error, .kClassType, .intersection:
            return false
        case .any, .stringStruct, .typeParam:
            return true
        case let .primitive(primitive, _):
            switch primitive {
            case .boolean, .byte, .short, .int, .float, .double:
                return true
            case .char, .long, .uint, .ulong, .ubyte, .ushort:
                return false
            }
        case let .classType(classType):
            let fqn = symbols.symbol(classType.classSymbol)?.fqName.map(interner.resolve) ?? []
            let joinedName = fqn.joined(separator: ".")
            if ["kotlin.BooleanArray", "kotlin.ByteArray", "kotlin.ShortArray", "kotlin.IntArray",
                "kotlin.FloatArray", "kotlin.DoubleArray"].contains(joinedName)
            {
                return true
            }
            if joinedName == "kotlin.Array" {
                return classType.args.allSatisfy { argument in
                    guard let argumentType = exportedTypeArgument(argument) else {
                        return false
                    }
                    return isJavaScriptExportableTypeLegacy(
                        argumentType,
                        allowUnit: false,
                        symbols: symbols,
                        types: types,
                        externalTypes: externalTypes,
                        interner: interner,
                        visited: nestedVisited
                    )
                }
            }
            let isExported = symbols.annotations(for: classType.classSymbol).contains {
                $0.annotationFQName == KnownCompilerAnnotation.jsExport.qualifiedName
            }
            guard isExported || externalTypes.contains(classType.classSymbol) else {
                return false
            }
            return classType.args.allSatisfy { argument in
                guard let argumentType = exportedTypeArgument(argument) else {
                    return false
                }
                return isJavaScriptExportableTypeLegacy(
                    argumentType,
                    allowUnit: false,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    interner: interner,
                    visited: nestedVisited
                )
            }
        case let .functionType(functionType):
            let allTypes = functionType.contextReceivers
                + (functionType.receiver.map { [$0] } ?? [])
                + functionType.params
            return allTypes.allSatisfy {
                isJavaScriptExportableTypeLegacy(
                    $0,
                    allowUnit: false,
                    symbols: symbols,
                    types: types,
                    externalTypes: externalTypes,
                    interner: interner,
                    visited: nestedVisited
                )
            } && isJavaScriptExportableTypeLegacy(
                functionType.returnType,
                allowUnit: true,
                symbols: symbols,
                types: types,
                externalTypes: externalTypes,
                interner: interner,
                visited: nestedVisited
            )
        }
    }

    private func exportedTypeArgument(_ argument: TypeArg) -> TypeID? {
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            type
        case .star:
            nil
        }
    }

    private func displayType(
        _ type: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> String {
        switch types.kind(of: type) {
        case .unit: "Unit"
        case .nullableUnit: "Unit?"
        case .platformUnit: "Unit!"
        case .nothing: "Nothing"
        case .any: "Any"
        case .stringStruct: "String"
        case let .primitive(primitive, _): primitive.kotlinName
        case let .classType(classType):
            symbols.symbol(classType.classSymbol)?.fqName.map(interner.resolve).joined(separator: ".") ?? "<type>"
        case .typeParam: "type parameter"
        case .functionType: "function type"
        case .intersection: "intersection type"
        case .kClassType: "KClass"
        case .error: "<error>"
        }
    }

    private func isJsExportAnnotationClass(
        _ annotation: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> Bool {
        symbols.symbol(annotation)?.fqName == KnownCompilerNames(interner: interner).kotlinJsJsExportFQName
    }

    private func collectExternalTypeSymbols(
        declID: DeclID,
        ast: ASTModule,
        bindings: BindingTable,
        into externalTypes: inout Set<SymbolID>
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }
        let isExternal: Bool = switch decl {
        case let .classDecl(value): value.modifiers.contains(.external)
        case let .interfaceDecl(value): value.modifiers.contains(.external)
        case let .objectDecl(value): value.modifiers.contains(.external)
        default: false
        }
        if isExternal, let symbol = bindings.declSymbols[declID] {
            externalTypes.insert(symbol)
        }
        for childID in nestedJsExportDeclarationIDs(in: decl) {
            collectExternalTypeSymbols(
                declID: childID,
                ast: ast,
                bindings: bindings,
                into: &externalTypes
            )
        }
    }

    private func nestedJsExportDeclarationIDs(in decl: Decl) -> [DeclID] {
        switch decl {
        case let .classDecl(value):
            value.memberFunctions + value.memberProperties + value.nestedClasses + value.nestedObjects
        case let .interfaceDecl(value):
            value.memberFunctions + value.memberProperties + value.nestedClasses + value.nestedObjects
        case let .objectDecl(value):
            value.memberFunctions + value.memberProperties + value.nestedClasses + value.nestedObjects
        default:
            []
        }
    }
}
