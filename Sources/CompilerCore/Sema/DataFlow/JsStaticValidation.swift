import Foundation

extension DataFlowSemaPhase {
    func validateJsStaticDeclarations(
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        globalOptInMarkerNames: [String]
    ) {
        for file in ast.sortedFiles {
            for annotation in file.annotations where isJsStaticAnnotation(
                annotation,
                in: file,
                symbols: symbols,
                interner: interner
            ) {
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
            for declID in file.topLevelDecls {
                validateJsStaticDeclaration(
                    declID,
                    isMember: false,
                    isClassCompanionMember: false,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }
        }
    }

    private func validateJsStaticDeclaration(
        _ declID: DeclID,
        isMember: Bool,
        isClassCompanionMember: Bool,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        globalOptInMarkerNames: [String]
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }
        var annotations = decl.annotations
        if case let .propertyDecl(property) = decl {
            annotations.append(contentsOf: property.getter?.annotations ?? [])
            annotations.append(contentsOf: property.setter?.annotations ?? [])
        }
        for annotation in annotations where isJsStaticAnnotation(
            annotation,
            in: file,
            symbols: symbols,
            interner: interner
        ) {
            validateExperimentalAnnotationOptIn(
                for: annotation,
                in: file,
                scopeSymbol: bindings.declSymbols[declID],
                range: decl.range,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
        }
        validateJsStaticAnnotationArguments(
            in: decl,
            file: file,
            symbols: symbols,
            diagnostics: diagnostics,
            interner: interner
        )

        switch decl {
        case let .funDecl(function):
            guard function.annotations.contains(where: {
                isJsStaticAnnotation($0, in: file, symbols: symbols, interner: interner)
            }) else {
                return
            }
            let functionVisibility = bindings.declSymbols[declID]
                .flatMap { symbols.symbol($0)?.visibility }
                ?? visibility(from: function.modifiers)
            if let plan = LeanParser.jsStaticPlan(
                origin: .function,
                isMember: isMember,
                inCompanion: isClassCompanionMember,
                visibility: functionVisibility,
                diagnostics: diagnostics,
                at: function.range
            ) {
                emitJsStaticDiagnostics(plan, at: function.range, diagnostics: diagnostics)
            }

        case let .propertyDecl(property):
            let propertySymbol = bindings.declSymbols[declID]
            let propertyVisibility = propertySymbol.flatMap { symbols.symbol($0)?.visibility }
                ?? visibility(from: property.modifiers)
            var candidates: [(AnnotationNode, LeanParser.JsStaticOrigin)] = property.annotations.map {
                ($0, .property)
            }
            for accessor in [property.getter, property.setter].compactMap({ $0 }) {
                let origin: LeanParser.JsStaticOrigin = accessor.kind == .getter ? .getter : .setter
                candidates.append(contentsOf: accessor.annotations.map { ($0, origin) })
            }

            var reported: [(AnnotationNode, LeanParser.JsStaticPlan.Site)] = []
            let isConst = property.modifiers.contains(.const)
            for (annotation, origin) in candidates where isJsStaticAnnotation(
                annotation,
                in: file,
                symbols: symbols,
                interner: interner
            ) {
                guard let plan = LeanParser.jsStaticPlan(
                    origin: origin,
                    useSiteTarget: annotation.useSiteTarget,
                    isMember: isMember,
                    inCompanion: isClassCompanionMember,
                    visibility: propertyVisibility,
                    getter: property.getter?.visibility,
                    setter: property.setter?.visibility,
                    isConst: isConst,
                    diagnostics: diagnostics,
                    at: property.range
                ), !reported.contains(where: { $0 == (annotation, plan.site) }) else {
                    continue
                }

                let range: SourceRange
                switch plan.site {
                case .ignored: continue
                case .declaration: range = property.range
                case .getter: range = property.getter?.range ?? property.range
                case .setter: range = property.setter?.range ?? property.range
                }
                reported.append((annotation, plan.site))
                emitJsStaticDiagnostics(plan, at: range, diagnostics: diagnostics)
            }

        case let .classDecl(classDecl):
            validateJsStaticMembers(
                classDecl.memberFunctions + classDecl.memberProperties,
                inClassCompanion: false,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
            let companion = classDecl.companionObject
            for nestedID in classDecl.nestedClasses + classDecl.nestedObjects where nestedID != companion {
                validateJsStaticDeclaration(
                    nestedID,
                    isMember: false,
                    isClassCompanionMember: false,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }
            if let companion {
                validateJsStaticDeclaration(
                    companion,
                    isMember: true,
                    isClassCompanionMember: true,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }

        case let .interfaceDecl(interfaceDecl):
            validateJsStaticMembers(
                interfaceDecl.memberFunctions + interfaceDecl.memberProperties,
                inClassCompanion: false,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
            let companion = interfaceDecl.companionObject
            for nestedID in interfaceDecl.nestedClasses + interfaceDecl.nestedObjects where nestedID != companion {
                validateJsStaticDeclaration(
                    nestedID,
                    isMember: false,
                    isClassCompanionMember: false,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }
            if let companion {
                validateJsStaticDeclaration(
                    companion,
                    isMember: true,
                    isClassCompanionMember: true,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }

        case let .objectDecl(objectDecl):
            validateJsStaticMembers(
                objectDecl.memberFunctions + objectDecl.memberProperties,
                inClassCompanion: isClassCompanionMember,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
            for nestedID in objectDecl.nestedClasses + objectDecl.nestedObjects {
                validateJsStaticDeclaration(
                    nestedID,
                    isMember: false,
                    isClassCompanionMember: false,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    globalOptInMarkerNames: globalOptInMarkerNames
                )
            }

        case .typeAliasDecl, .enumEntryDecl:
            break
        }
    }

    private func validateJsStaticMembers(
        _ members: [DeclID],
        inClassCompanion: Bool,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        globalOptInMarkerNames: [String]
    ) {
        for memberID in members {
            validateJsStaticDeclaration(
                memberID,
                isMember: true,
                isClassCompanionMember: inClassCompanion,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                globalOptInMarkerNames: globalOptInMarkerNames
            )
        }
    }

    private func emitJsStaticDiagnostics(
        _ plan: LeanParser.JsStaticPlan,
        at range: SourceRange,
        diagnostics: DiagnosticEngine
    ) {
        if plan.outsideCompanion {
            diagnostics.error(
                "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION",
                "Only members of class companion objects can be annotated with '@JsStatic'.",
                range: range
            )
        }
        if plan.nonPublic {
            diagnostics.error(
                "KSWIFTK-SEMA-JS-STATIC-ON-NON-PUBLIC-MEMBER",
                "Only public members of class companion objects can be annotated with '@JsStatic'.",
                range: range
            )
        }
        if plan.constProperty {
            diagnostics.error(
                "KSWIFTK-SEMA-JS-STATIC-ON-CONST",
                "'@JsStatic' annotation is useless for const.",
                range: range
            )
        }
    }

    private func isJsStaticAnnotation(
        _ annotation: AnnotationNode,
        in file: ASTFile,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = resolveAnnotationSymbol(
            named: annotation.name,
            in: file,
            symbols: symbols,
            interner: interner
        ) else {
            return false
        }
        return symbols.symbol(symbol)?.fqName == KnownCompilerNames(interner: interner).kotlinJsJsStaticFQName
    }

    private func validateJsStaticAnnotationArguments(
        in decl: Decl,
        file: ASTFile,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        let annotations: [AnnotationNode]
        switch decl {
        case let .propertyDecl(property):
            annotations = property.annotations
                + (property.getter?.annotations ?? [])
                + (property.setter?.annotations ?? [])
        default:
            annotations = decl.annotations
        }

        var reported: [AnnotationNode] = []
        for annotation in annotations where !annotation.arguments.isEmpty && !reported.contains(annotation) {
            guard let symbol = resolveAnnotationSymbol(
                named: annotation.name,
                in: file,
                symbols: symbols,
                interner: interner
            ), let fqName = symbols.symbol(symbol)?.fqName.map(interner.resolve).joined(separator: ".")
            else {
                continue
            }

            let annotationName: String
            switch fqName {
            case "kotlin.js.JsStatic": annotationName = "JsStatic"
            case "kotlin.js.ExperimentalJsStatic": annotationName = "ExperimentalJsStatic"
            default: continue
            }
            reported.append(annotation)
            diagnostics.error(
                "KSWIFTK-SEMA-JS-ANNOTATION-TOO-MANY-ARGUMENTS",
                "Annotation '@\(annotationName)' does not accept arguments.",
                range: decl.range
            )
        }
    }
}
