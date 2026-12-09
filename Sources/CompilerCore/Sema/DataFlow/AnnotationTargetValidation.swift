import Foundation

private struct AnnotationTargetResolutionContext {
    let types: TypeSystem
    let propertyValidator: DeclarationPositionValidator
    let bindings: BindingTable
    let sourceManager: SourceManager?
    var jvmTarget: JVMTarget? = nil
    var hasInferredBodies = false
    var enclosingFQName: [InternedString] = []
    var lexicalEnclosingFQNames: [[InternedString]] = []
    var localTypeParameters: [InternedString: SymbolID] = [:]

    func within(_ owner: [InternedString]) -> Self {
        var nested = self
        nested.enclosingFQName = owner
        if !owner.isEmpty { nested.lexicalEnclosingFQNames.insert(owner, at: 0) }
        return nested
    }
}

extension DataFlowSemaPhase {
    func registerPrimaryConstructorPropertyAnnotations(
        for classDecl: ClassDecl,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        sourceManager: SourceManager?,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        lexicalEnclosingFQNames: [[InternedString]] = []
    ) {
        guard let file = ast.file(for: classDecl.range.start.file) else { return }
        let filesByID = Dictionary(uniqueKeysWithValues: ast.sortedFiles.map { ($0.fileID.rawValue, $0) })
        // BuildAST emits these properties in parameter order. Pair declarations
        // within this class, rather than looking up a same-named property.
        let properties = classDecl.memberProperties.compactMap { declaration -> (DeclID, PropertyDecl)? in
            guard case let .propertyDecl(property) = ast.arena.decl(declaration),
                  property.isSynthesizedPrimaryConstructorProperty else { return nil }
            return (declaration, property)
        }
        let propertyParameters = classDecl.primaryConstructorParams.enumerated().filter { $0.element.isProperty }
        for ((index, parameter), (propertyID, property)) in zip(propertyParameters, properties) {
            guard property.name == parameter.name,
                  let propertySymbol = bindings.declSymbols[propertyID] else { continue }
            if let owner = symbols.parentSymbol(for: propertySymbol),
               let constructor = symbols.symbols(atDeclSite: classDecl.range).first(where: {
                   symbols.symbol($0)?.kind == .constructor && symbols.parentSymbol(for: $0) == owner
               }), let signature = symbols.functionSignature(for: constructor),
               index < signature.parameterTypes.count {
                let parameterType = parameter.isVararg
                    ? symbols.propertyType(for: propertySymbol) ?? signature.parameterTypes[index]
                    : signature.parameterTypes[index]
                bindings.primaryConstructorPropertyParameters[propertySymbol] = (
                    parameter, parameterType, constructor
                )
            }
            guard !parameter.annotations.isEmpty,
                  bindings.primaryConstructorPropertyAnnotations[propertySymbol] == nil
            else { continue }
            let enclosingName = Array((symbols.symbol(propertySymbol)?.fqName ?? []).dropLast())
            var resolvedNames: [String: String] = [:]
            let annotations = parameter.annotations.filter { annotation in
                guard annotation.useSiteTarget == nil || annotation.useSiteTarget?.lowercased() == "property",
                      let annotationSymbol = resolveAnnotationSymbol(
                          named: annotation.name, in: file, symbols: symbols, interner: interner, types: types,
                          enclosingFQName: enclosingName, lexicalEnclosingFQNames: lexicalEnclosingFQNames
                      ), let targets = annotationTargets(
                          for: annotationSymbol, symbols: symbols, filesByID: filesByID, interner: interner
                      ), targets.contains("PROPERTY")
                else { return false }
                if annotation.useSiteTarget == nil && targets.contains("VALUE_PARAMETER") { return false }
                if let usage = annotation.usageID, let symbol = symbols.symbol(annotationSymbol) {
                    resolvedNames[usage] = symbol.fqName.map(interner.resolve).joined(separator: ".")
                }
                return true
            }
            bindings.primaryConstructorPropertyAnnotations[propertySymbol] = annotations
            // The synthesized property's AST range is the whole class. Limit
            // @Suppress to this parameter's annotations/default initializer.
            let annotationTokens = parameter.annotations.flatMap { $0.constructionTokens ?? [] }
            let parameterRange = annotationTokens.first.flatMap { first in
                annotationTokens.last.map { last in
                    SourceRange(start: first.range.start,
                        end: parameter.defaultValue.flatMap { ast.arena.exprRange($0)?.end } ?? last.range.end)
                }
            }
            registerAnnotations(
                annotations, symbol: propertySymbol, declRange: parameterRange,
                sourceFileID: file.fileID, sourceFile: file, sourceManager: sourceManager,
                interner: interner, symbols: symbols, diagnostics: diagnostics
            )
            let records = symbols.annotations(for: propertySymbol).map { annotation in
                MetadataAnnotationRecord(
                    annotationFQName: annotation.usageID.flatMap { resolvedNames[$0] } ?? annotation.annotationFQName,
                    arguments: annotation.arguments, useSiteTarget: annotation.useSiteTarget,
                    retention: annotation.retention, usageID: annotation.usageID,
                    factorySymbol: annotation.factorySymbol, factoryLinkName: annotation.factoryLinkName
                )
            }
            symbols.setAnnotations(records, for: propertySymbol)
        }
    }

    /// Called after body inference so speculative diagnostics cannot discard
    /// target errors from a nominal that was already registered in that probe.
    func validateDeferredAnnotationTargets(
        ast: ASTModule, symbols: SymbolTable, types: TypeSystem, bindings: BindingTable,
        diagnostics: DiagnosticEngine, interner: StringInterner,
        sourceManager: SourceManager? = nil, jvmTarget: JVMTarget? = nil
    ) {
        let pending = bindings.takePendingAnnotationTargets()
        guard !pending.isEmpty else { return }
        let filesByID = Dictionary(uniqueKeysWithValues: ast.sortedFiles.map { ($0.fileID.rawValue, $0) })
        for declID in pending.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let decl = ast.arena.decl(declID), let file = ast.file(for: decl.range.start.file) else { continue }
            let resolutionContext = AnnotationTargetResolutionContext(
                types: types,
                propertyValidator: DeclarationPositionValidator(astArena: ast.arena, interner: interner, diagnostics: nil),
                bindings: bindings,
                sourceManager: sourceManager,
                jvmTarget: jvmTarget,
                hasInferredBodies: true,
                lexicalEnclosingFQNames: pending[declID] ?? []
            )
            validateAnnotationTargets(
                declID: declID, file: file, ast: ast, symbols: symbols, bindings: bindings,
                diagnostics: diagnostics, interner: interner, filesByID: filesByID,
                resolutionContext: resolutionContext,
                isTopLevel: file.topLevelDecls.contains(declID)
            )
        }
    }

    func validateAnnotationTargets(
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        sourceManager: SourceManager? = nil, jvmTarget: JVMTarget? = nil
    ) {
        let resolutionContext = AnnotationTargetResolutionContext(
            types: types,
            propertyValidator: DeclarationPositionValidator(astArena: ast.arena, interner: interner, diagnostics: nil),
            bindings: bindings,
            sourceManager: sourceManager,
            jvmTarget: jvmTarget
        )
        let filesByID = Dictionary(uniqueKeysWithValues: ast.sortedFiles.map { ($0.fileID.rawValue, $0) })

        for file in ast.sortedFiles {
            validateFileAnnotationTargets(
                file: file,
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: resolutionContext
            )

            for declID in file.topLevelDecls {
                validateAnnotationTargets(
                    declID: declID,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: resolutionContext,
                    isTopLevel: true
                )
            }
        }

        validateExpressionAnnotationTargets(
            ast: ast, symbols: symbols, types: types, bindings: bindings,
            diagnostics: diagnostics, interner: interner, filesByID: filesByID,
            sourceManager: sourceManager
        )
    }

    private func validateExpressionAnnotationTargets(
        ast: ASTModule, symbols: SymbolTable, types: TypeSystem, bindings: BindingTable,
        diagnostics: DiagnosticEngine, interner: StringInterner, filesByID: [Int32: ASTFile],
        sourceManager: SourceManager?
    ) {
        let annotationsByExpr = ast.arena.annotatedExpressions
        let owners = ast.arena.decls.enumerated().compactMap { index, decl -> (SourceRange, [InternedString])? in
            guard let symbol = bindings.declSymbols[DeclID(rawValue: Int32(index))],
                  let owner = symbols.symbol(symbol) else { return nil }
            return (decl.range, owner.fqName)
        }
        validateBodyEmbeddedTypeAnnotations(
            ast: ast, owners: owners, types: types, bindings: bindings,
            symbols: symbols, diagnostics: diagnostics, interner: interner,
            filesByID: filesByID, sourceManager: sourceManager
        )
        guard !annotationsByExpr.isEmpty else { return }
        // Compound-assignment and inc/dec desugars mirror the leading
        // annotation onto both the operand and the rewritten assignment
        // expression; validate each source annotation occurrence once.
        var seenAnnotationUsages: Set<String> = []
        for exprID in annotationsByExpr.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let range = ast.arena.exprRange(exprID), let file = ast.file(for: range.start.file) else { continue }
            let enclosingOwners = owners.filter { $0.0.contains(range) }.sorted {
                ($0.0.end.offset - $0.0.start.offset) < ($1.0.end.offset - $1.0.start.offset)
            }.map { $0.1 }
            let resolutionContext = AnnotationTargetResolutionContext(
                types: types,
                propertyValidator: DeclarationPositionValidator(astArena: ast.arena, interner: interner, diagnostics: nil),
                bindings: bindings,
                sourceManager: sourceManager,
                enclosingFQName: enclosingOwners.first ?? [],
                lexicalEnclosingFQNames: enclosingOwners
            )
            // A local `fun` declaration's annotations are declaration-site,
            // not expression-site: they validate against FUNCTION targets
            // like member functions (KUU-4290). Local val/var (and
            // destructuring) declarations likewise validate against
            // LOCAL_VARIABLE targets (KUU-4284). Lambda and anonymous-function
            // literals keep the expression site, where FUNCTION-targeted
            // annotations are accepted through `isFunctionLiteral`.
            let usageSite: AnnotationUsageSite = {
                if case .localFunDecl = ast.arena.expr(exprID) {
                    return .function
                }
                if case .localDecl = ast.arena.expr(exprID) {
                    return .localVariable
                }
                if case .destructuringDecl = ast.arena.expr(exprID) {
                    return .localVariable
                }
                if case .lambdaLiteral = ast.arena.expr(exprID) {
                    return .expression(isFunctionLiteral: true)
                }
                return .expression(isFunctionLiteral: ast.arena.isAnonymousFunction(exprID))
            }()
            let annotations = annotationsByExpr[exprID] ?? []
            validateAnnotationRepeatability(
                annotations: annotations, file: file, symbols: symbols,
                diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
            )
            for annotation in annotations {
                let isMirroredUsage = annotation.usageID.map { !seenAnnotationUsages.insert($0).inserted } ?? false
                // A mirrored copy still registers its own range: the operand
                // copy covers only the assignment target, not the assigned value.
                if let symbolID = resolveAnnotationSymbol(
                    named: annotation.name, in: file, symbols: symbols, interner: interner,
                    types: types, enclosingFQName: resolutionContext.enclosingFQName,
                    lexicalEnclosingFQNames: enclosingOwners
                ), let symbol = symbols.symbol(symbolID),
                   symbol.fqName == KnownCompilerNames(interner: interner).kotlinSuppressFQName {
                    let concatenatedArguments = concatenatedExpressionAnnotationArguments(annotation)
                    for (index, argument) in annotation.arguments.enumerated() where !concatenatedArguments.contains(index) {
                        guard let literal = extractKotlinStringLiteralContent(argument) else { continue }
                        let code = literal.isRaw ? literal.content : decodeKotlinStringEscapes(literal.content)
                        if !code.isEmpty { diagnostics.addSuppression(code: code, range: range) }
                    }
                }
                if isMirroredUsage { continue }
                validateAnnotationTarget(
                    annotation: annotation, site: usageSite, ownerRange: range,
                    decl: nil, file: file, propertySymbol: nil, symbols: symbols,
                    diagnostics: diagnostics, interner: interner, filesByID: filesByID,
                    resolutionContext: resolutionContext
                )
            }
        }
    }

    /// Kotlin 2.3.10 reads suppression names from literals, leaving string
    /// concatenations unsuppressed even though annotation metadata folds them.
    private func concatenatedExpressionAnnotationArguments(_ annotation: AnnotationNode) -> Set<Int> {
        guard let tokens = annotation.constructionTokens,
              let opening = AnnotationParsingSupport.constructionArgumentListStart(in: tokens, name: annotation.name) else { return [] }
        var concatenated: Set<Int> = []
        var argument = 0
        var paren = 1
        var bracket = 0
        var brace = 0
        for token in tokens.dropFirst(opening + 1) {
            switch token.kind {
            case .symbol(.comma) where paren == 1 && bracket == 0 && brace == 0:
                argument += 1
            case .symbol(.plus): concatenated.insert(argument)
            case .symbol(.lParen): paren += 1
            case .symbol(.rParen): paren -= 1
            case .symbol(.lBracket): bracket += 1
            case .symbol(.rBracket): bracket -= 1
            case .symbol(.lBrace): brace += 1
            case .symbol(.rBrace): brace -= 1
            default: break
            }
            if paren == 0 { break }
        }
        return concatenated
    }

    private func validateBodyEmbeddedTypeAnnotations(
        ast: ASTModule,
        owners: [(SourceRange, [InternedString])],
        types: TypeSystem,
        bindings: BindingTable,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        sourceManager: SourceManager?
    ) {
        for (index, expr) in ast.arena.exprs.enumerated() {
            let exprID = ExprID(rawValue: Int32(index))
            var typeRefs: [TypeRefID] = []
            switch expr {
            case let .localDecl(_, _, typeAnnotation, _, _, _, _):
                if let typeAnnotation {
                    typeRefs.append(typeAnnotation)
                }
            case let .call(_, typeArgs, _, _),
                 let .memberCall(_, _, typeArgs, _, _),
                 let .safeMemberCall(_, _, typeArgs, _, _):
                typeRefs.append(contentsOf: typeArgs)
            case let .isCheck(_, type, _, _):
                typeRefs.append(type)
            case let .asCast(_, type, _, _):
                typeRefs.append(type)
            case let .objectLiteral(superTypes, _, _):
                typeRefs.append(contentsOf: superTypes)
            case let .localFunDecl(_, receiverType, valueParams, returnType, _, _, _, typeParams, _):
                if let receiverType {
                    typeRefs.append(receiverType)
                }
                typeRefs.append(contentsOf: valueParams.compactMap(\.type))
                if let returnType {
                    typeRefs.append(returnType)
                }
                for typeParam in typeParams {
                    typeRefs.append(contentsOf: typeParam.upperBounds)
                }
            case let .tryExpr(_, catchClauses, _, _):
                typeRefs.append(contentsOf: catchClauses.compactMap(\.paramType))
            case .callableRef:
                if let typeRef = ast.arena.callableRefReceiverTypeRef(for: exprID) {
                    typeRefs.append(typeRef)
                }
            default:
                break
            }
            // `validateTypeAnnotationTargets` only acts on `.annotated` refs,
            // so skip the enclosing-owner filter+sort entirely when none of
            // the expression's type references can carry a type annotation —
            // otherwise every typed expression pays an `owners`-scale pass
            // (a real quadratic on source-profile stdlib compiles, KUU-3956).
            guard !typeRefs.isEmpty,
                  typeRefs.contains(where: { typeRefContainsAnnotations($0, arena: ast.arena) }),
                  let range = ast.arena.exprRange(exprID),
                  let file = ast.file(for: range.start.file) else { continue }
            let enclosingOwners = owners.filter { $0.0.contains(range) }.sorted {
                ($0.0.end.offset - $0.0.start.offset) < ($1.0.end.offset - $1.0.start.offset)
            }.map { $0.1 }
            let resolutionContext = AnnotationTargetResolutionContext(
                types: types,
                propertyValidator: DeclarationPositionValidator(astArena: ast.arena, interner: interner, diagnostics: nil),
                bindings: bindings,
                sourceManager: sourceManager,
                enclosingFQName: enclosingOwners.first ?? [],
                lexicalEnclosingFQNames: enclosingOwners
            )
            for typeRef in typeRefs {
                validateTypeAnnotationTargets(
                    typeRefID: typeRef,
                    ownerRange: range,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: resolutionContext
                )
            }
        }
    }

    private func typeRefContainsAnnotations(_ typeRefID: TypeRefID, arena: ASTArena) -> Bool {
        guard let typeRef = arena.typeRef(typeRefID) else {
            return false
        }
        switch typeRef {
        case .named, .qualifiedNamed:
            return (typeRef.namedType?.args ?? []).contains { arg in
                switch arg {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    typeRefContainsAnnotations(inner, arena: arena)
                case .star:
                    false
                }
            }
        case let .functionType(_, receiver, params, returnType, _, _):
            if let receiver, typeRefContainsAnnotations(receiver, arena: arena) {
                return true
            }
            return params.contains { typeRefContainsAnnotations($0, arena: arena) }
                || typeRefContainsAnnotations(returnType, arena: arena)
        case let .intersection(parts):
            return parts.contains { typeRefContainsAnnotations($0, arena: arena) }
        case .annotated:
            return true
        }
    }

    private func validateFileAnnotationTargets(
        file: ASTFile,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        guard !file.annotations.isEmpty else {
            return
        }

        validateAnnotationRepeatability(
            annotations: file.annotations, file: file, symbols: symbols,
            diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
        )
        for annotation in file.annotations {
            validateAnnotationTarget(
                annotation: annotation,
                site: .file,
                ownerRange: file.range,
                decl: nil,
                file: file,
                propertySymbol: nil,
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: resolutionContext
            )
        }
    }

    private func validateAnnotationTargets(
        declID: DeclID,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext,
        isTopLevel: Bool = false
    ) {
        guard let decl = ast.arena.decl(declID) else {
            return
        }
        let symbolID = bindings.declSymbols[declID]
        let ownerSymbol = symbolID.flatMap { symbols.symbol($0) }
        var resolutionContext = resolutionContext
        if let ownerSymbol {
            resolutionContext.enclosingFQName = Array(ownerSymbol.fqName.dropLast())
        }
        var memberResolutionContext = resolutionContext.within(ownerSymbol?.fqName ?? [])
        if let symbolID {
            memberResolutionContext.localTypeParameters = localTypeParameters(
                for: symbolID, symbols: symbols, types: resolutionContext.types
            )
        }

        let isJvmRecord = decl.annotations.contains { annotation in
            guard let annotationID = resolveAnnotationSymbol(
                named: annotation.name, in: file, symbols: symbols, interner: interner,
                types: resolutionContext.types, enclosingFQName: resolutionContext.enclosingFQName,
                lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames
            ), let symbol = symbols.symbol(annotationID) else { return false }
            return symbol.fqName == KnownCompilerNames(interner: interner).kotlinJvmJvmRecordFQName
        }
        if isJvmRecord, case .classDecl = decl, !resolutionContext.hasInferredBodies {
            // Accessor bodies must be resolved before a local named `field` can
            // be distinguished from a reference to a record's backing field.
            bindings.deferAnnotationTargets(declID, lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames)
            return
        }
        if isJvmRecord {
            validateJvmRecordDeclaration(
                decl, ownerSymbol: ownerSymbol, file: file, ast: ast, symbols: symbols,
                bindings: bindings, diagnostics: diagnostics, interner: interner,
                resolutionContext: resolutionContext
            )
        }

        validateAnnotationRepeatability(
            annotations: decl.annotations, file: file, symbols: symbols,
            diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
        )
        for typeParam in annotationTypeParameters(in: decl) {
            validateAnnotationRepeatability(
                annotations: typeParam.annotations, file: file, symbols: symbols,
                diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
            )
            for annotation in typeParam.annotations {
                validateAnnotationTarget(
                    annotation: annotation,
                    site: .typeParameter,
                    ownerRange: decl.range,
                    decl: decl,
                    file: file,
                    propertySymbol: nil,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: resolutionContext
                )
            }
        }

        if !resolutionContext.hasInferredBodies, !decl.annotations.isEmpty,
           case let .propertyDecl(property) = decl,
           property.explicitBackingField == nil,
           resolutionContext.propertyValidator.accessorHasBody(property.getter),
           !property.isVar || resolutionContext.propertyValidator.accessorHasBody(property.setter),
           resolutionContext.propertyValidator.accessorUsesBackingField(property.getter)
               || resolutionContext.propertyValidator.accessorUsesBackingField(property.setter)
        {
            bindings.deferAnnotationTargets(declID, lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames)
            return
        }

        for annotation in decl.annotations {
            guard let site = annotationUsageSite(
                for: annotation, on: decl, ownerSymbol: ownerSymbol, diagnostics: diagnostics
            ) else {
                continue
            }
            validateAnnotationTarget(
                annotation: annotation,
                site: site,
                ownerRange: decl.range,
                decl: decl,
                file: file,
                propertySymbol: ownerSymbol?.kind == .property ? symbolID : nil,
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: resolutionContext,
                isTopLevel: isTopLevel
            )
        }

        validateTypeAnnotationTargets(
            in: decl,
            file: file,
            ast: ast,
            symbols: symbols,
            diagnostics: diagnostics,
            interner: interner,
            filesByID: filesByID,
            resolutionContext: memberResolutionContext
        )

        switch decl {
        case let .classDecl(classDecl):
            validateMemberAnnotationTargets(
                declIDs: classDecl.memberFunctions + classDecl.memberProperties
                    + classDecl.nestedClasses + classDecl.nestedObjects
                    + classDecl.enumEntries.flatMap(\.nestedClasses),
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: memberResolutionContext
            )
            if let companion = classDecl.companionObject {
                validateAnnotationTargets(
                    declID: companion,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: memberResolutionContext
                )
            }
            validateAnnotationRepeatability(
                annotations: classDecl.primaryConstructorAnnotations, file: file, symbols: symbols,
                diagnostics: diagnostics, interner: interner, resolutionContext: memberResolutionContext
            )
            for annotation in classDecl.primaryConstructorAnnotations {
                validateAnnotationTarget(
                    annotation: annotation,
                    site: .constructor,
                    ownerRange: decl.range,
                    decl: decl,
                    file: file,
                    propertySymbol: nil,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: memberResolutionContext
                )
            }
            for param in classDecl.primaryConstructorParams {
                validateValueParamAnnotations(
                    param: param, ownerDecl: decl, file: file,
                    symbols: symbols, diagnostics: diagnostics,
                    interner: interner, filesByID: filesByID, resolutionContext: memberResolutionContext
                )
            }
            for ctor in classDecl.secondaryConstructors {
                validateAnnotationRepeatability(
                    annotations: ctor.annotations, file: file, symbols: symbols,
                    diagnostics: diagnostics, interner: interner, resolutionContext: memberResolutionContext
                )
                for annotation in ctor.annotations {
                    validateAnnotationTarget(
                        annotation: annotation,
                        site: .constructor,
                        ownerRange: decl.range,
                        decl: decl,
                        file: file,
                        propertySymbol: nil,
                        symbols: symbols,
                        diagnostics: diagnostics,
                        interner: interner,
                        filesByID: filesByID,
                        resolutionContext: memberResolutionContext
                    )
                }
                for param in ctor.valueParams {
                    validateValueParamAnnotations(
                        param: param, ownerDecl: decl, file: file,
                        symbols: symbols, diagnostics: diagnostics,
                        interner: interner, filesByID: filesByID, resolutionContext: memberResolutionContext
                    )
                }
            }
            for entry in classDecl.enumEntries {
                validateAnnotationRepeatability(
                    annotations: entry.annotations, file: file, symbols: symbols,
                    diagnostics: diagnostics, interner: interner, resolutionContext: memberResolutionContext
                )
                for annotation in entry.annotations {
                    validateAnnotationTarget(
                        annotation: annotation,
                        site: .enumEntry,
                        ownerRange: decl.range,
                        decl: decl,
                        file: file,
                        propertySymbol: nil,
                        symbols: symbols,
                        diagnostics: diagnostics,
                        interner: interner,
                        filesByID: filesByID,
                        resolutionContext: memberResolutionContext
                    )
                }
            }
        case let .interfaceDecl(interfaceDecl):
            validateMemberAnnotationTargets(
                declIDs: interfaceDecl.memberFunctions + interfaceDecl.memberProperties + interfaceDecl.nestedClasses + interfaceDecl.nestedObjects,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: memberResolutionContext
            )
            if let companion = interfaceDecl.companionObject {
                validateAnnotationTargets(
                    declID: companion,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    bindings: bindings,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: memberResolutionContext
                )
            }
        case let .objectDecl(objectDecl):
            validateMemberAnnotationTargets(
                declIDs: objectDecl.memberFunctions + objectDecl.memberProperties + objectDecl.nestedClasses + objectDecl.nestedObjects,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: memberResolutionContext
            )
        case let .funDecl(funDecl):
            for param in funDecl.valueParams {
                validateValueParamAnnotations(
                    param: param, ownerDecl: decl, file: file,
                    symbols: symbols, diagnostics: diagnostics,
                    interner: interner, filesByID: filesByID, resolutionContext: resolutionContext
                )
            }
        case let .propertyDecl(property):
            for accessor in [property.getter, property.setter].compactMap({ $0 }) {
                validateAnnotationRepeatability(
                    annotations: accessor.annotations, file: file, symbols: symbols,
                    diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
                )
                for annotation in accessor.annotations {
                    validateAnnotationTarget(
                        annotation: annotation,
                        site: accessor.kind == .getter ? .getter : .setter,
                        ownerRange: accessor.range, decl: decl, file: file,
                        propertySymbol: symbolID, symbols: symbols,
                        diagnostics: diagnostics, interner: interner,
                        filesByID: filesByID,
                        resolutionContext: resolutionContext
                    )
                }
            }
        case .typeAliasDecl, .enumEntryDecl:
            break
        }
    }

    private func validateJvmRecordDeclaration(
        _ decl: Decl,
        ownerSymbol: SemanticSymbol?,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        if let plan = jvmRecordValidationPlanWithLean(
            decl,
            ownerSymbol: ownerSymbol,
            file: file,
            ast: ast,
            symbols: symbols,
            bindings: bindings,
            interner: interner,
            resolutionContext: resolutionContext
        ) {
            guard case let .classDecl(record) = decl else {
                for event in plan where event.kind == 3 {
                    diagnostics.error(
                        "KSWIFTK-SEMA-JVM-RECORD",
                        "@JvmRecord requires a data or full value class.",
                        range: decl.range
                    )
                }
                return
            }
            let superEntries = record.superTypeEntries
            let propertyRanges = record.memberProperties.compactMap { propertyID -> SourceRange? in
                guard case let .propertyDecl(property) = ast.arena.decl(propertyID),
                      !property.isSynthesizedPrimaryConstructorProperty else { return nil }
                return property.range
            }
            for event in plan {
                let message: String
                let range: SourceRange
                switch event.kind {
                case 0:
                    message = "@JvmRecord requires JVM target 16 or later."
                    range = record.range
                case 1:
                    message = "@JvmRecord cannot be used on a local class."
                    range = record.range
                case 2:
                    message = "@JvmRecord requires a final, non-inner class."
                    range = record.range
                case 3:
                    message = "@JvmRecord requires a data or full value class."
                    range = record.range
                case 4:
                    message = "@JvmRecord requires at least one primary constructor parameter."
                    range = record.range
                case 5:
                    message = "@JvmRecord constructor properties must be val."
                    range = record.range
                case 6:
                    message = "Only the last @JvmRecord constructor parameter may be vararg."
                    range = record.range
                case 7:
                    message = "@JvmRecord cannot delegate an interface."
                    range = event.target < superEntries.count ? (superEntries[event.target].range ?? record.range) : record.range
                case 8:
                    message = "@JvmRecord cannot extend a class."
                    range = event.target < superEntries.count ? (superEntries[event.target].range ?? record.range) : record.range
                case 9:
                    message = "@JvmRecord cannot declare additional instance fields."
                    range = event.target < propertyRanges.count ? propertyRanges[event.target] : record.range
                default:
                    continue
                }
                diagnostics.error("KSWIFTK-SEMA-JVM-RECORD", message, range: range)
            }
            return
        }
        validateJvmRecordDeclarationLegacy(
            decl,
            ownerSymbol: ownerSymbol,
            file: file,
            ast: ast,
            symbols: symbols,
            bindings: bindings,
            diagnostics: diagnostics,
            interner: interner,
            resolutionContext: resolutionContext
        )
    }

    private func jvmRecordValidationPlanWithLean(
        _ decl: Decl,
        ownerSymbol: SemanticSymbol?,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        interner: StringInterner,
        resolutionContext: AnnotationTargetResolutionContext
    ) -> [(kind: Int, target: Int)]? {
        guard case let .classDecl(record) = decl else {
            return LeanParser.jvmRecordValidationDiagnostics(
                bytes: [0, 0, 0, 0, 0], paramCount: 0, superCount: 0, propertyCount: 0
            )
        }

        let targetTooOld: UInt8 = if let target = resolutionContext.jvmTarget, !target.supportsJvmRecords { 1 } else { 0 }
        let isLocal: UInt8 = ownerSymbol?.flags.contains(.synthetic) == true ? 1 : 0
        let invalidShape: UInt8 = record.isInner || record.modifiers.contains(.open) || record.modifiers.contains(.abstract)
            || record.modifiers.contains(.sealed) || record.modifiers.contains(.enumModifier) ? 1 : 0
        let isFullValue = isFullValueClassDeclaration(record, imports: file.imports, enabled: true, interner: interner)
        let dataOrFullValue: UInt8 = record.modifiers.contains(.data) || isFullValue ? 1 : 0

        var bytes: [UInt8] = [1, targetTooOld, isLocal, invalidShape, dataOrFullValue]
        for parameter in record.primaryConstructorParams {
            bytes.append(parameter.isMutableProperty ? 1 : 0)
            bytes.append(parameter.isVararg ? 1 : 0)
        }
        for entry in record.superTypeEntries {
            bytes.append(entry.delegateExpression != nil ? 1 : 0)
            bytes.append(entry.hasConstructorCallSyntax ? 1 : 0)
            var resolvesToClassLike = false
            if entry.delegateExpression == nil,
               let type = resolveTypeRef(
                   entry.typeRef, ast: ast, symbols: symbols, types: resolutionContext.types,
                   interner: interner, sourceManager: resolutionContext.sourceManager,
                   relativeOwnerFQName: resolutionContext.enclosingFQName,
                   currentPackageFQName: file.packageFQName, imports: file.imports
               ), case let .classType(classType) = resolutionContext.types.kind(of: type),
               let superSymbol = symbols.symbol(classType.classSymbol),
               superSymbol.kind == .class || superSymbol.kind == .enumClass || superSymbol.kind == .object {
                resolvesToClassLike = true
            }
            bytes.append(resolvesToClassLike ? 1 : 0)
        }
        var propertyCount = 0
        for propertyID in record.memberProperties {
            guard case let .propertyDecl(property) = ast.arena.decl(propertyID),
                  !property.isSynthesizedPrimaryConstructorProperty else { continue }
            propertyCount += 1
            let offending = property.delegateExpression != nil || propertyAllowsFieldTarget(
                property, symbol: bindings.declSymbols[propertyID], symbols: symbols,
                validator: resolutionContext.propertyValidator, bindings: bindings
            )
            bytes.append(offending ? 1 : 0)
        }
        guard let plan = LeanParser.jvmRecordValidationDiagnostics(
            bytes: bytes,
            paramCount: record.primaryConstructorParams.count,
            superCount: record.superTypeEntries.count,
            propertyCount: propertyCount
        ) else { return nil }
        for event in plan {
            switch event.kind {
            case 0 ... 6:
                guard event.target == 0 else { return nil }
            case 7, 8:
                guard event.target >= 0 && event.target < record.superTypeEntries.count else { return nil }
            case 9:
                guard event.target >= 0 && event.target < propertyCount else { return nil }
            default:
                return nil
            }
        }
        return plan
    }

    private func validateJvmRecordDeclarationLegacy(
        _ decl: Decl,
        ownerSymbol: SemanticSymbol?,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        guard case let .classDecl(record) = decl else {
            diagnostics.error("KSWIFTK-SEMA-JVM-RECORD", "@JvmRecord requires a data or full value class.", range: decl.range)
            return
        }
        func reject(_ message: String, at range: SourceRange) {
            diagnostics.error("KSWIFTK-SEMA-JVM-RECORD", message, range: range)
        }
        if let target = resolutionContext.jvmTarget, !target.supportsJvmRecords {
            reject("@JvmRecord requires JVM target 16 or later.", at: record.range)
            return
        }
        if ownerSymbol?.flags.contains(.synthetic) == true {
            reject("@JvmRecord cannot be used on a local class.", at: record.range)
            return
        }
        if record.isInner || record.modifiers.contains(.open) || record.modifiers.contains(.abstract)
            || record.modifiers.contains(.sealed) || record.modifiers.contains(.enumModifier) {
            reject("@JvmRecord requires a final, non-inner class.", at: record.range)
            return
        }
        let isFullValue = isFullValueClassDeclaration(record, imports: file.imports, enabled: true, interner: interner)
        guard record.modifiers.contains(.data) || isFullValue else {
            reject("@JvmRecord requires a data or full value class.", at: record.range)
            return
        }
        if record.primaryConstructorParams.isEmpty {
            reject("@JvmRecord requires at least one primary constructor parameter.", at: record.range)
        }
        for (index, parameter) in record.primaryConstructorParams.enumerated() {
            if parameter.isMutableProperty {
                reject("@JvmRecord constructor properties must be val.", at: record.range)
            }
            if parameter.isVararg && index != record.primaryConstructorParams.count - 1 {
                reject("Only the last @JvmRecord constructor parameter may be vararg.", at: record.range)
            }
        }
        for entry in record.superTypeEntries {
            if entry.delegateExpression != nil {
                reject("@JvmRecord cannot delegate an interface.", at: entry.range ?? record.range)
                continue
            }
            if entry.hasConstructorCallSyntax {
                reject("@JvmRecord cannot extend a class.", at: entry.range ?? record.range)
                continue
            }
            if let type = resolveTypeRef(
                entry.typeRef, ast: ast, symbols: symbols, types: resolutionContext.types,
                interner: interner, sourceManager: resolutionContext.sourceManager,
                relativeOwnerFQName: resolutionContext.enclosingFQName,
                currentPackageFQName: file.packageFQName, imports: file.imports
            ), case let .classType(classType) = resolutionContext.types.kind(of: type),
               let superSymbol = symbols.symbol(classType.classSymbol),
               superSymbol.kind == .class || superSymbol.kind == .enumClass || superSymbol.kind == .object {
                reject("@JvmRecord cannot extend a class.", at: entry.range ?? record.range)
            }
        }
        for propertyID in record.memberProperties {
            guard case let .propertyDecl(property) = ast.arena.decl(propertyID),
                  !property.isSynthesizedPrimaryConstructorProperty else { continue }
            if property.delegateExpression != nil || propertyAllowsFieldTarget(
                property, symbol: bindings.declSymbols[propertyID], symbols: symbols,
                validator: resolutionContext.propertyValidator, bindings: bindings
            ) {
                reject("@JvmRecord cannot declare additional instance fields.", at: property.range)
            }
        }
    }

    private func validateValueParamAnnotations(
        param: ValueParamDecl,
        ownerDecl: Decl,
        file: ASTFile,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        validateAnnotationRepeatability(
            annotations: param.annotations, file: file, symbols: symbols,
            diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
        )
        for annotation in param.annotations {
            let site: AnnotationUsageSite
            switch annotation.useSiteTarget?.lowercased() {
            case nil:
                site = param.isProperty ? .constructorPropertyParameter : .valueParameter
            case "param", "setparam":
                site = .valueParameter
            case "field":
                site = .paramField
            case "get":
                site = .getter
            case "set":
                site = .setter
            case "property":
                site = .property(explicitUseSiteTarget: true)
            case "delegate":
                site = .delegate
            default:
                site = .valueParameter
            }
            validateAnnotationTarget(
                annotation: annotation,
                site: site,
                ownerRange: ownerDecl.range,
                decl: ownerDecl,
                file: file,
                propertySymbol: nil,
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: resolutionContext
            )
        }
    }

    private func validateMemberAnnotationTargets(
        declIDs: [DeclID],
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        bindings: BindingTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        for declID in declIDs {
            validateAnnotationTargets(
                declID: declID,
                file: file,
                ast: ast,
                symbols: symbols,
                bindings: bindings,
                diagnostics: diagnostics,
                interner: interner,
                filesByID: filesByID,
                resolutionContext: resolutionContext
            )
        }
    }

    private func annotationTypeParameters(in decl: Decl) -> [TypeParamDecl] {
        switch decl {
        case let .classDecl(classDecl):
            classDecl.typeParams
        case let .interfaceDecl(interfaceDecl):
            interfaceDecl.typeParams
        case let .funDecl(function):
            function.typeParams
        case let .propertyDecl(property):
            property.typeParams
        case let .typeAliasDecl(typeAlias):
            typeAlias.typeParams
        case .objectDecl, .enumEntryDecl:
            []
        }
    }

    private func validateAnnotationRepeatability(
        annotations: [AnnotationNode],
        file: ASTFile,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        guard annotations.count > 1 else { return }

        var seenUseSitesByAnnotation: [SymbolID: Set<String>] = [:]
        for annotation in annotations {
            guard let annotationSymbolID = resolveAnnotationSymbol(
                named: annotation.name,
                in: file,
                symbols: symbols,
                interner: interner,
                types: resolutionContext.types,
                enclosingFQName: resolutionContext.enclosingFQName,
                lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames
            ), symbols.symbol(annotationSymbolID)?.kind == .annotationClass else {
                continue
            }

            let useSiteTarget = annotation.useSiteTarget?.lowercased() ?? ""
            guard seenUseSitesByAnnotation[annotationSymbolID, default: []].insert(useSiteTarget).inserted else {
                let isRepeatable = symbols.annotations(for: annotationSymbolID).contains {
                    KnownCompilerAnnotation.repeatable.matches($0.annotationFQName)
                        || KnownCompilerAnnotation.jvmRepeatable.matches($0.annotationFQName)
                }
                if !isRepeatable {
                    diagnostics.error(
                        "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE",
                        "This annotation is not repeatable.",
                        range: annotation.constructionTokens?.first?.range
                    )
                }
                continue
            }
        }
    }

    private func validateAnnotationTarget(
        annotation: AnnotationNode,
        site: AnnotationUsageSite,
        ownerRange: SourceRange?,
        decl: Decl?,
        file: ASTFile,
        propertySymbol: SymbolID?,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext,
        ast: ASTModule? = nil,
        isTopLevel: Bool = false
    ) {
        guard let annotationSymbolID = resolveAnnotationSymbol(
            named: annotation.name,
            in: file,
            symbols: symbols,
            interner: interner,
            types: resolutionContext.types,
            enclosingFQName: resolutionContext.enclosingFQName,
            lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames
        ), let annotationSymbol = symbols.symbol(annotationSymbolID),
              annotationSymbol.kind == .annotationClass
        else {
            // An annotation name must resolve at every use site, including
            // declarations. Bundled stdlib sources can rely on annotations
            // omitted from the compiler's reduced surface, and built-in names
            // may be recognized by the compiler without a declaration.
            if resolutionContext.sourceManager?.origin(of: file.fileID)?.isBundledStdlib != true,
               !KnownCompilerAnnotation.isKnownBuiltInAnnotation(annotation.name) {
                diagnostics.error(
                    "KSWIFTK-SEMA-0022",
                    "Unresolved reference '\(annotation.name)'.",
                    range: annotation.constructionTokens?.first?.range ?? ownerRange
                )
            }
            return
        }

        if resolutionContext.jvmTarget != nil,
           annotationSymbol.fqName.map({ interner.resolve($0) }).joined(separator: ".") == KnownCompilerAnnotation.jvmSynchronized.qualifiedName {
            let synchronizedSite: Bool
            switch site {
            case .function, .getter, .setter:
                synchronizedSite = true
            default:
                synchronizedSite = false
            }
            if synchronizedSite,
               let owner = symbols.lookup(fqName: resolutionContext.enclosingFQName),
               symbols.symbol(owner)?.kind == .interface {
                diagnostics.error(
                    "KSWIFTK-SEMA-ANNOTATION-TARGET",
                    "'@Synchronized' annotation cannot be used on interface members.",
                    range: annotation.constructionTokens?.first?.range ?? ownerRange
                )
                return
            }
        }

        if case .getter = site,
           symbols.annotations(for: annotationSymbolID).contains(where: {
               KnownCompilerAnnotation.requiresOptIn.matches($0.annotationFQName)
           }) {
            diagnostics.error(
                "KSWIFTK-SEMA-OPT-IN-GETTER",
                "Opt-in requirement marker annotation cannot be used on getter.",
                range: ownerRange
            )
            return
        }

        // kotlinc rejects opt-in requirement markers on local variables:
        // `@ExperimentalApi val x = ...` cannot grant itself the way a
        // function or property marker can. `@OptIn` itself is not a marker,
        // so it still reaches the LOCAL_VARIABLE target check below.
        if case .localVariable = site,
           symbols.annotations(for: annotationSymbolID).contains(where: {
               KnownCompilerAnnotation.requiresOptIn.matches($0.annotationFQName)
           }) {
            diagnostics.error(
                "KSWIFTK-SEMA-OPT-IN-LOCAL-VARIABLE",
                "Opt-in requirement marker annotation cannot be used on local variable.",
                range: ownerRange
            )
            return
        }

        // kotlinc rejects '@SubclassOptInRequired' on annotation classes: an
        // opt-in marker cannot require opt-in for subclassing itself, even
        // though its '@Target(AnnotationTarget.CLASS)' set technically covers
        // annotation classes.
        let subclassOptInRequiredFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("SubclassOptInRequired"),
        ]
        if annotationSymbol.fqName == subclassOptInRequiredFQName,
           case .classLike(.annotationClass) = site {
            diagnostics.error(
                "KSWIFTK-SEMA-ANNOTATION-TARGET",
                "'@SubclassOptInRequired' is not applicable to 'annotation class'.",
                range: ownerRange
            )
            return
        }

        guard let allowedTargets = annotationTargets(
            for: annotationSymbolID,
            symbols: symbols,
            filesByID: filesByID,
            interner: interner
        ) else {
            return
        }

        guard annotationTarget(
            site: site,
            allowedTargets: allowedTargets,
            decl: decl,
            propertySymbol: propertySymbol,
            symbols: symbols,
            propertyValidator: resolutionContext.propertyValidator,
            bindings: resolutionContext.bindings
        ) else {
            diagnostics.error(
                "KSWIFTK-SEMA-ANNOTATION-TARGET",
                annotationTargetMessage(
                    annotationName: annotation.name,
                    site: site
                ),
                range: ownerRange
            )
            return
        }

        if case .type = site {
            validateTypeAnnotationTypeArguments(
                annotation: annotation,
                annotationSymbolID: annotationSymbolID,
                file: file,
                ast: ast,
                symbols: symbols,
                diagnostics: diagnostics,
                interner: interner,
                resolutionContext: resolutionContext
            )
        }

        let expectRefinementFQName = ["kotlin", "experimental", "ExpectRefinement"].map {
            interner.intern($0)
        }
        if annotationSymbol.fqName == expectRefinementFQName,
           !isTopLevel || !isExpectDeclaration(decl)
        {
            diagnostics.error(
                "KSWIFTK-SEMA-EXPECT-REFINEMENT",
                "Only top-level 'expect' declarations can be annotated with '@ExpectRefinement'.",
                range: ownerRange
            )
        }
    }

    private func localTypeParameters(
        for symbolID: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> [InternedString: SymbolID] {
        var chain: [SymbolID] = []
        var current: SymbolID? = symbolID
        while let id = current {
            chain.append(id)
            current = symbols.parentSymbol(for: id)
        }
        var result: [InternedString: SymbolID] = [:]
        func add(_ parameter: SymbolID) {
            guard let name = symbols.symbol(parameter)?.name else { return }
            result[name] = parameter
        }
        func isNominalBoundary(_ id: SymbolID) -> Bool {
            guard let symbol = symbols.symbol(id) else { return false }
            if symbol.flags.contains(.localDeclSynthetic) { return false }
            switch symbol.kind {
            case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                return true
            default:
                return false
            }
        }
        func addTypeParameters(of id: SymbolID) {
            for parameter in types.nominalTypeParameterSymbols(for: id) { add(parameter) }
            if symbols.symbol(id)?.kind == .typeAlias {
                for parameter in symbols.typeAliasTypeParameters(for: id) { add(parameter) }
            }
            if let signature = symbols.functionSignature(for: id) {
                for parameter in signature.typeParameterSymbols { add(parameter) }
            }
        }
        guard let first = chain.first else { return result }
        addTypeParameters(of: first)
        var child = first
        var index = 1
        while index < chain.count {
            let parent = chain[index]
            let childCapturesParent = isNominalBoundary(child)
                ? symbols.symbol(child)?.flags.contains(.innerClass) == true
                : true
            if !childCapturesParent { break }
            addTypeParameters(of: parent)
            child = parent
            index += 1
        }
        return result
    }

    private func validateTypeAnnotationTypeArguments(
        annotation: AnnotationNode,
        annotationSymbolID: SymbolID,
        file: ASTFile,
        ast: ASTModule?,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        guard let ast, let tokens = annotation.constructionTokens, !tokens.isEmpty else { return }
        let nameTokenCount = AnnotationParsingSupport.qualifiedNameTokenCount(for: annotation.name)
        let typeArgumentsStart = min(nameTokenCount, tokens.count)
        guard typeArgumentsStart < tokens.count,
              tokens[typeArgumentsStart].kind == .symbol(.lessThan),
              let typeArgumentsEnd = AnnotationParsingSupport.endOfTypeArguments(in: tokens, at: typeArgumentsStart)
        else { return }

        let inner = tokens[(typeArgumentsStart + 1)..<(typeArgumentsEnd - 1)]
        guard let argumentRanges = LeanParser.annotationTypeArgumentRanges(inner, diagnostics: diagnostics) else { return }
        let arguments = argumentRanges.map { Array(tokens[$0]) }
        let typeConstructorSymbolID = resolveAnnotationSymbol(
            named: annotation.name,
            in: file,
            symbols: symbols,
            interner: interner,
            types: resolutionContext.types,
            enclosingFQName: resolutionContext.enclosingFQName,
            lexicalEnclosingFQNames: resolutionContext.lexicalEnclosingFQNames,
            expandTypeAliases: false
        ) ?? annotationSymbolID
        let isTypeAlias = symbols.symbol(typeConstructorSymbolID)?.kind == .typeAlias
        let aliasParameterCount = symbols.typeAliasTypeParameters(for: typeConstructorSymbolID).count
        let nominalParameterCount = resolutionContext.types.nominalTypeParameterSymbols(for: typeConstructorSymbolID).count
        let lessThanRange = tokens[typeArgumentsStart].range

        struct ParsedArgument {
            let bodyTokens: [Token]
            let isSingleStar: Bool
            let parsed: TypeRefParserCore.TypeRefParseResult?
            let bodyState: UInt8
            let variance: UInt8
            let sourceRange: SourceRange?
        }

        let parsedArguments: [ParsedArgument] = arguments.map { argument in
            var bodyTokens = argument
            var variance: UInt8 = 0
            if let first = bodyTokens.first,
               first.kind == .keyword(.in) || first.kind == .softKeyword(.out)
            {
                variance = first.kind == .keyword(.in) ? 1 : 2
                bodyTokens.removeFirst()
            }
            let isSingleStar = bodyTokens.count == 1 && bodyTokens[0].kind == .symbol(.star)
            let parsed: TypeRefParserCore.TypeRefParseResult?
            if bodyTokens.isEmpty || isSingleStar {
                parsed = nil
            } else {
                parsed = TypeRefParserCore.parseTypeRefPrefix(
                    ArraySlice(bodyTokens),
                    interner: interner,
                    astArena: ast.arena,
                    options: .declaration
                )
            }
            let bodyState: UInt8
            if bodyTokens.isEmpty {
                bodyState = 0
            } else if isSingleStar {
                bodyState = 2
            } else if let parsed {
                bodyState = parsed.consumed == bodyTokens.count ? 2 : 3
            } else {
                bodyState = 1
            }
            return ParsedArgument(
                bodyTokens: bodyTokens,
                isSingleStar: isSingleStar,
                parsed: parsed,
                bodyState: bodyState,
                variance: variance,
                sourceRange: argument.first?.range
            )
        }

        // A variance-only argument is an empty type argument after removing
        // its projection prefix; retaining the prefix range gives its diagnostic
        // the same source location as the original Swift implementation.

        let plan = LeanParser.annotationTypeArgumentPlan(
            isTypeAlias: isTypeAlias,
            aliasParameterCount: aliasParameterCount,
            nominalParameterCount: nominalParameterCount,
            lessThanRange: lessThanRange,
            arguments: parsedArguments.map {
                (variance: $0.variance, bodyState: $0.bodyState, isSingleStar: $0.isSingleStar, range: $0.sourceRange)
            }
        ) ?? {
            let expectedCount = isTypeAlias ? aliasParameterCount : nominalParameterCount
            let decisions = parsedArguments.map { argument -> LeanAnnotationTypeArgumentDecision in
                let action: LeanAnnotationTypeArgumentDecision.Action
                if argument.isSingleStar { action = .skip }
                else if argument.bodyState == 2 { action = .resolve }
                else { action = .invalid }
                return LeanAnnotationTypeArgumentDecision(action: action, range: argument.sourceRange)
            }
            return LeanAnnotationTypeArgumentPlan(
                expectedCount: expectedCount,
                hasArityMismatch: arguments.count != expectedCount,
                lessThanRange: lessThanRange,
                arguments: decisions
            )
        }()

        if plan.hasArityMismatch {
            diagnostics.error(
                "KSWIFTK-SEMA-0495",
                "Type argument count mismatch for annotation class \(annotation.name): expected \(plan.expectedCount), got \(arguments.count).",
                range: plan.lessThanRange
            )
        }

        for (argument, decision) in zip(parsedArguments, plan.arguments) {
            switch decision.action {
            case .skip:
                continue
            case .invalid:
                if !argument.bodyTokens.isEmpty, !argument.isSingleStar {
                    _ = TypeRefParserCore.parseTypeRefPrefix(
                        ArraySlice(argument.bodyTokens),
                        interner: interner,
                        astArena: ast.arena,
                        options: .declaration,
                        diagnostics: diagnostics
                    )
                }
                diagnostics.error(
                    "KSWIFTK-SEMA-0495",
                    "Invalid type argument for annotation class \(annotation.name).",
                    range: decision.range
                )
                continue
            case .resolve:
                guard let parsed = argument.parsed,
                      parsed.consumed == argument.bodyTokens.count else { continue }
                _ = resolveTypeRef(
                    parsed.ref,
                    ast: ast,
                    symbols: symbols,
                    types: resolutionContext.types,
                    interner: interner,
                    sourceManager: resolutionContext.sourceManager,
                    localTypeParameters: resolutionContext.localTypeParameters,
                    relativeOwnerFQName: resolutionContext.enclosingFQName,
                    currentPackageFQName: file.packageFQName,
                    imports: file.imports,
                    diagnostics: diagnostics,
                    usageRange: plan.lessThanRange
                )
            }
        }
    }

    private func isExpectDeclaration(_ decl: Decl?) -> Bool {
        guard let decl else {
            return false
        }
        switch decl {
        case let .classDecl(classDecl):
            return classDecl.modifiers.contains(.expect)
        case let .interfaceDecl(interfaceDecl):
            return interfaceDecl.modifiers.contains(.expect)
        case let .objectDecl(objectDecl):
            return objectDecl.modifiers.contains(.expect)
        default:
            return false
        }
    }

    private func annotationUsageSite(
        for annotation: AnnotationNode,
        on decl: Decl,
        ownerSymbol: SemanticSymbol?,
        diagnostics: DiagnosticEngine
    ) -> AnnotationUsageSite? {
        if let target = annotation.useSiteTarget {
            let category: LeanParser.AnnotationDeclCategory = switch decl {
            case .classDecl, .interfaceDecl, .objectDecl: .classLike
            case .funDecl: .function
            case .propertyDecl: .property
            case .typeAliasDecl: .typeAlias
            case .enumEntryDecl: .enumEntry
            }
            switch LeanParser.explicitAnnotationUsageSite(
                target, on: category, diagnostics: diagnostics,
                at: annotation.constructionTokens?.first?.range ?? decl.range
            ) {
            case .property: return .property(explicitUseSiteTarget: true)
            case .field: return .field
            case .delegate: return .delegate
            case .getter: return .getter
            case .setter: return .setter
            case .extensionReceiver: return .extensionReceiver
            case nil: return nil
            }
        }

        switch decl {
        case .classDecl, .interfaceDecl, .objectDecl:
            return .classLike(ownerSymbol?.kind ?? fallbackClassLikeKind(for: decl))
        case .funDecl:
            return .function
        case .propertyDecl:
            return .property(explicitUseSiteTarget: false)
        case .typeAliasDecl:
            return .typeAlias
        case .enumEntryDecl:
            return .enumEntry
        }
    }

    private func fallbackClassLikeKind(for decl: Decl) -> SymbolKind {
        switch decl {
        case .interfaceDecl:
            return .interface
        case .objectDecl:
            return .object
        default:
            return .class
        }
    }

    private func annotationTargets(
        for annotationSymbol: SymbolID,
        symbols: SymbolTable,
        filesByID: [Int32: ASTFile],
        interner: StringInterner
    ) -> Set<String>? {
        guard let symbol = symbols.symbol(annotationSymbol),
              symbol.kind == .annotationClass
        else {
            return nil
        }

        var sawTargetMeta = false
        var allowedTargets: Set<String> = []
        for meta in symbols.annotations(for: annotationSymbol) {
            guard isTargetMetaAnnotation(
                meta,
                for: annotationSymbol,
                symbols: symbols,
                filesByID: filesByID,
                interner: interner
            ) else {
                continue
            }
            sawTargetMeta = true
            allowedTargets.formUnion(parseAnnotationTargets(from: meta.arguments))
        }

        // Kotlin's default annotation target set includes every declaration
        // target except FILE. In particular, opt-in marker annotations without
        // an explicit @Target must not become file annotations.
        return sawTargetMeta ? allowedTargets : Self.defaultDeclarationAnnotationTargets
    }

    private static let defaultDeclarationAnnotationTargets: Set<String> = [
        "CLASS",
        "ANNOTATION_CLASS",
        "TYPE_PARAMETER",
        "PROPERTY",
        "FIELD",
        "LOCAL_VARIABLE",
        "VALUE_PARAMETER",
        "CONSTRUCTOR",
        "FUNCTION",
        "PROPERTY_GETTER",
        "PROPERTY_SETTER",
        "TYPE",
        "EXPRESSION",
        "TYPEALIAS",
    ]

    private func isTargetMetaAnnotation(
        _ annotation: MetadataAnnotationRecord,
        for annotationSymbol: SymbolID,
        symbols: SymbolTable,
        filesByID: [Int32: ASTFile],
        interner: StringInterner
    ) -> Bool {
        let builtInTargetFQName: [InternedString] = [
            "kotlin",
            "annotation",
            "Target",
        ].map { interner.intern($0) }
        if annotation.annotationFQName == KnownCompilerAnnotation.target.qualifiedName {
            return true
        }

        guard let sourceFileID = symbols.sourceFileID(for: annotationSymbol),
              let sourceFile = filesByID[sourceFileID.rawValue]
        else {
            return false
        }

        guard let resolvedSymbolID = resolveAnnotationSymbol(
            named: annotation.annotationFQName,
            in: sourceFile,
            symbols: symbols,
            interner: interner
        ), let resolvedSymbol = symbols.symbol(resolvedSymbolID)
        else {
            return false
        }

        return resolvedSymbol.fqName == builtInTargetFQName
    }

    private func parseAnnotationTargets(from arguments: [String]) -> Set<String> {
        let knownTargets: Set<String> = [
            "CLASS",
            "ANNOTATION_CLASS",
            "TYPE_PARAMETER",
            "PROPERTY",
            "FIELD",
            "LOCAL_VARIABLE",
            "VALUE_PARAMETER",
            "CONSTRUCTOR",
            "FUNCTION",
            "PROPERTY_GETTER",
            "PROPERTY_SETTER",
            "TYPE",
            "EXPRESSION",
            "FILE",
            "TYPEALIAS",
        ]

        var parsed: Set<String> = []
        for argument in arguments {
            let value = SemaAnnotationArgument.value(argument)
            let tokens = value.split { character in
                !(character.isLetter || character.isNumber || character == "_")
            }
            for token in tokens {
                let candidate = String(token).uppercased()
                if knownTargets.contains(candidate) {
                    parsed.insert(candidate)
                }
            }
        }
        return parsed
    }

    private func annotationTarget(
        site: AnnotationUsageSite,
        allowedTargets: Set<String>,
        decl: Decl?,
        propertySymbol: SymbolID?,
        symbols: SymbolTable,
        propertyValidator: DeclarationPositionValidator,
        bindings: BindingTable
    ) -> Bool {
        switch site {
        case let .classLike(kind):
            if allowedTargets.contains("CLASS") {
                return true
            }
            return kind == .annotationClass && allowedTargets.contains("ANNOTATION_CLASS")
        case .function:
            return allowedTargets.contains("FUNCTION")
        case .constructor:
            return allowedTargets.contains("CONSTRUCTOR")
        case .valueParameter:
            return allowedTargets.contains("VALUE_PARAMETER")
        case .extensionReceiver:
            guard case let .funDecl(functionDecl)? = decl,
                  functionDecl.receiverType != nil
            else { return false }
            return allowedTargets.contains("VALUE_PARAMETER")
        case .typeParameter:
            return allowedTargets.contains("TYPE_PARAMETER")
        case .constructorPropertyParameter:
            var applicableTargets: Set<String> = ["VALUE_PARAMETER", "PROPERTY", "FIELD"]
            if isAnnotationClassDecl(decl) { applicableTargets.remove("FIELD") }
            return !allowedTargets.isDisjoint(with: applicableTargets)
        case .enumEntry:
            return allowedTargets.contains("FIELD") || allowedTargets.contains("CLASS")
        case let .property(explicitUseSiteTarget):
            if allowedTargets.contains("PROPERTY") {
                return true
            }
            guard !explicitUseSiteTarget,
                  let propertyDecl = decl.flatMap(propertyDecl(from:)),
                  propertyAllowsFieldTarget(propertyDecl, symbol: propertySymbol, symbols: symbols,
                                            validator: propertyValidator, bindings: bindings)
            else {
                return false
            }
            return allowedTargets.contains("FIELD")
        case .getter:
            return allowedTargets.contains("PROPERTY_GETTER")
        case .setter:
            return allowedTargets.contains("PROPERTY_SETTER")
        case .field:
            guard let propertyDecl = decl.flatMap(propertyDecl(from:)),
                  propertyAllowsFieldTarget(propertyDecl, symbol: propertySymbol, symbols: symbols,
                                            validator: propertyValidator, bindings: bindings)
            else {
                return false
            }
            return allowedTargets.contains("FIELD")
        case .paramField:
            guard !isAnnotationClassDecl(decl) else { return false }
            return allowedTargets.contains("FIELD")
        case .delegate:
            let hasDelegate = propertySymbol.map { symbols.delegateStorageSymbol(for: $0) != nil } == true
                || decl.flatMap(propertyDecl(from:))?.delegateExpression != nil
            guard hasDelegate else { return false }
            return allowedTargets.contains("FIELD")
        case .file:
            return allowedTargets.contains("FILE")
        case .type:
            return allowedTargets.contains("TYPE")
        case .localVariable:
            return allowedTargets.contains("LOCAL_VARIABLE")
        case let .expression(isFunctionLiteral):
            return allowedTargets.contains("EXPRESSION") || (isFunctionLiteral && allowedTargets.contains("FUNCTION"))
        case .typeAlias:
            return allowedTargets.contains("TYPEALIAS")
        }
    }

    private func annotationTargetMessage(
        annotationName: String,
        site: AnnotationUsageSite
    ) -> String {
        let targetDescription = annotationTargetDescription(for: site)
        return "Annotation '\(annotationName)' is not applicable to \(targetDescription)."
    }

    private func annotationTargetDescription(
        for site: AnnotationUsageSite
    ) -> String {
        switch site {
        case .classLike(let kind):
            switch kind {
            case .annotationClass:
                return "an annotation class declaration"
            case .enumClass:
                return "an enum class declaration"
            case .interface:
                return "an interface declaration"
            case .object:
                return "an object declaration"
            default:
                return "a class declaration"
            }
        case .function:
            return "a function"
        case .constructor:
            return "a constructor"
        case .valueParameter:
            return "a value parameter"
        case .extensionReceiver:
            return "an extension receiver"
        case .typeParameter:
            return "a type parameter"
        case .constructorPropertyParameter:
            return "a constructor property parameter"
        case .enumEntry:
            return "an enum entry"
        case .property:
            return "a property"
        case .getter:
            return "a property getter"
        case .setter:
            return "a property setter"
        case .field:
            return "a backing field"
        case .paramField:
            return "a constructor parameter's backing field"
        case .delegate:
            return "a delegate storage field"
        case .file:
            return "the file"
        case .type:
            return "a type usage"
        case .localVariable:
            return "a local variable"
        case .expression:
            return "an expression"
        case .typeAlias:
            return "a type alias declaration"
        }
    }

    private func propertyDecl(from decl: Decl?) -> PropertyDecl? {
        guard case let .propertyDecl(propertyDecl)? = decl else {
            return nil
        }
        return propertyDecl
    }

    private func isAnnotationClassDecl(_ decl: Decl?) -> Bool {
        guard case let .classDecl(classDecl)? = decl else { return false }
        return classDecl.modifiers.contains(.annotationClass)
    }

    private func propertyAllowsFieldTarget(
        _ propertyDecl: PropertyDecl,
        symbol: SymbolID?,
        symbols: SymbolTable,
        validator: DeclarationPositionValidator,
        bindings: BindingTable
    ) -> Bool {
        guard propertyDecl.receiverType == nil,
              propertyDecl.delegateExpression == nil,
              !propertyDecl.modifiers.contains(.abstract)
        else { return false }
        if let symbol {
            if symbols.symbol(symbol)?.flags.contains(.abstractType) == true { return false }
            if let owner = symbols.parentSymbol(for: symbol), symbols.symbol(owner)?.kind == .interface { return false }
        }
        if propertyDecl.explicitBackingField != nil { return true }
        let backingField = symbol.map { symbols.backingFieldSymbol(for: $0) ?? $0 }
        let usesBackingField: (ExprID) -> Bool = { expression in
            guard let backingField else { return false }
            return bindings.identifierSymbol(for: expression) == backingField
        }
        return !validator.accessorHasBody(propertyDecl.getter)
            || (propertyDecl.isVar && !validator.accessorHasBody(propertyDecl.setter))
            || validator.accessorUsesBackingField(propertyDecl.getter, isBackingFieldReference: usesBackingField)
            || validator.accessorUsesBackingField(propertyDecl.setter, isBackingFieldReference: usesBackingField)
    }

    private enum AnnotationUsageSite {
        case classLike(SymbolKind)
        case function
        case constructor
        case valueParameter
        case extensionReceiver
        case typeParameter
        case constructorPropertyParameter
        case enumEntry
        case property(explicitUseSiteTarget: Bool)
        case getter
        case setter
        case field
        case paramField
        case delegate
        case file
        case type
        case expression(isFunctionLiteral: Bool)
        case localVariable
        case typeAlias
    }
}

private extension DataFlowSemaPhase {
    func validateTypeAnnotationTargets(
        in decl: Decl,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        switch decl {
        case let .classDecl(classDecl):
            for superType in classDecl.superTypeEntries {
                validateTypeAnnotationTargets(
                    typeRefID: superType.typeRef,
                    ownerRange: classDecl.range,
                    file: file,
                    ast: ast,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: resolutionContext
                )
            }
            let constructorParameters = classDecl.primaryConstructorParams
                + classDecl.secondaryConstructors.flatMap(\.valueParams)
            for param in constructorParameters {
                if let type = param.type {
                    validateTypeAnnotationTargets(typeRefID: type, ownerRange: classDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
                }
            }
        case let .interfaceDecl(interfaceDecl):
            for superType in interfaceDecl.superTypes {
                validateTypeAnnotationTargets(typeRefID: superType, ownerRange: interfaceDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
        case let .funDecl(funDecl):
            if let receiverType = funDecl.receiverType {
                validateTypeAnnotationTargets(typeRefID: receiverType, ownerRange: funDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
            for param in funDecl.valueParams {
                if let type = param.type {
                    validateTypeAnnotationTargets(typeRefID: type, ownerRange: funDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
                }
            }
            if let returnType = funDecl.returnType {
                validateTypeAnnotationTargets(typeRefID: returnType, ownerRange: funDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
        case let .propertyDecl(propertyDecl):
            if let receiverType = propertyDecl.receiverType {
                validateTypeAnnotationTargets(typeRefID: receiverType, ownerRange: propertyDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
            if let type = propertyDecl.type {
                validateTypeAnnotationTargets(typeRefID: type, ownerRange: propertyDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
            if let fieldType = propertyDecl.explicitBackingField?.type {
                validateTypeAnnotationTargets(typeRefID: fieldType, ownerRange: propertyDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
        case let .typeAliasDecl(typeAliasDecl):
            if let underlyingType = typeAliasDecl.underlyingType {
                validateTypeAnnotationTargets(typeRefID: underlyingType, ownerRange: typeAliasDecl.range, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
        case let .objectDecl(objectDecl):
            for entry in objectDecl.superTypeEntries {
                validateTypeAnnotationTargets(
                    typeRefID: entry.typeRef, ownerRange: objectDecl.range,
                    file: file, ast: ast, symbols: symbols, diagnostics: diagnostics,
                    interner: interner, filesByID: filesByID, resolutionContext: resolutionContext
                )
            }
        case .enumEntryDecl:
            break
        }
    }

    func validateTypeAnnotationTargets(
        typeRefID: TypeRefID,
        ownerRange: SourceRange?,
        file: ASTFile,
        ast: ASTModule,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        filesByID: [Int32: ASTFile],
        resolutionContext: AnnotationTargetResolutionContext
    ) {
        guard let typeRef = ast.arena.typeRef(typeRefID) else {
            return
        }

        switch typeRef {
        case .named, .qualifiedNamed:
            for arg in typeRef.namedType?.args ?? [] {
                switch arg {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    validateTypeAnnotationTargets(typeRefID: inner, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
                case .star:
                    break
                }
            }
        case let .functionType(_, receiver, params, returnType, _, _):
            if let receiver {
                validateTypeAnnotationTargets(typeRefID: receiver, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
            for param in params {
                validateTypeAnnotationTargets(typeRefID: param, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
            validateTypeAnnotationTargets(typeRefID: returnType, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
        case let .intersection(parts):
            for part in parts {
                validateTypeAnnotationTargets(typeRefID: part, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
            }
        case let .annotated(base, annotations):
            validateAnnotationRepeatability(
                annotations: annotations, file: file, symbols: symbols,
                diagnostics: diagnostics, interner: interner, resolutionContext: resolutionContext
            )
            for annotation in annotations {
                validateAnnotationTarget(
                    annotation: annotation,
                    site: .type,
                    ownerRange: ownerRange,
                    decl: nil,
                    file: file,
                    propertySymbol: nil,
                    symbols: symbols,
                    diagnostics: diagnostics,
                    interner: interner,
                    filesByID: filesByID,
                    resolutionContext: resolutionContext,
                    ast: ast
                )
            }
            validateTypeAnnotationTargets(typeRefID: base, ownerRange: ownerRange, file: file, ast: ast, symbols: symbols, diagnostics: diagnostics, interner: interner, filesByID: filesByID, resolutionContext: resolutionContext)
        }
    }
}
