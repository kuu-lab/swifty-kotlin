extension TypeCheckDriver {
    func resolveCallInferringSelectedReturn(
        candidates: [SymbolID],
        call: CallExpr,
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        preserveMemberExtensionAmbiguity: Bool = false,
        ctx: TypeInferenceContext
    ) -> ResolvedCall {
        func resolve(expecting type: TypeID?) -> ResolvedCall {
            ctx.resolver.resolveCall(
                candidates: candidates,
                call: call,
                expectedType: type,
                implicitReceiverType: implicitReceiverType,
                preserveMemberExtensionAmbiguity: preserveMemberExtensionAmbiguity,
                ctx: ctx.sema
            )
        }
        let hasUninferredReturn = candidates.contains { candidate in
            inferredReturnFunctions[candidate] != nil
                && !checkedInferredReturnFunctions.contains(candidate)
                && !checkingInferredReturnFunctions.contains(candidate)
        }
        if hasUninferredReturn {
            let inputSelection = resolve(expecting: nil)
            if inputSelection.diagnostic == nil, let chosen = inputSelection.chosenCallee {
                inferFunctionReturnTypesIfNeeded(for: [chosen])
            }
        }
        return resolve(expecting: expectedType)
    }

    func inferDelegatedForwardingMethodReturnTypesIfNeeded(for candidates: [SymbolID]) {
        let forwardingMethods = candidates.compactMap { candidate -> (forwarding: SymbolID, source: SymbolID)? in
            guard let info = sema.symbols.classDelegationForwardingMethodInfo(for: candidate) else {
                return nil
            }
            return (candidate, info.interfaceMethodSymbol)
        }
        guard !forwardingMethods.isEmpty else { return }

        inferFunctionReturnTypesIfNeeded(for: forwardingMethods.map(\.source))

        for method in forwardingMethods {
            guard let sourceSignature = sema.symbols.functionSignature(for: method.source),
                  let forwardingSignature = sema.symbols.functionSignature(for: method.forwarding),
                  let returnType = sema.symbols.substitutedClassDelegationForwardingMethodReturnType(
                    sourceSignature.returnType,
                    for: method.forwarding,
                    types: sema.types
                  )
            else {
                continue
            }
            if forwardingSignature.returnType != returnType {
                sema.symbols.setFunctionSignature(
                    forwardingSignature.replacingReturnType(returnType),
                    for: method.forwarding
                )
            }
        }
    }

    func registerInferredReturnFunctions(
        in declarationID: DeclID,
        context: TypeInferenceContext,
        visited: inout Set<DeclID>
    ) {
        guard visited.insert(declarationID).inserted,
              let declaration = ast.arena.decl(declarationID)
        else { return }

        func registerMembers(
            properties: [DeclID],
            functions: () -> [DeclID],
            nested: () -> [DeclID],
            context: TypeInferenceContext,
            initialLocals: LocalBindings,
            visited: inout Set<DeclID>
        ) {
            registerInferredMemberProperties(
                properties, context: context, initialLocals: initialLocals
            )
            for memberFunction in functions() {
                registerInferredReturnFunctions(in: memberFunction, context: context, visited: &visited)
            }
            for nestedDeclaration in nested() {
                registerInferredReturnFunctions(
                    in: nestedDeclaration,
                    context: contextForNestedMember(nestedDeclaration, parent: context),
                    visited: &visited
                )
            }
        }

        switch declaration {
        case .funDecl:
            registerInferredReturnFunction(for: declarationID, context: context)

        case let .classDecl(classDecl):
            guard let symbol = sema.bindings.declSymbols[declarationID] else { return }
            var nestedObjects = classDecl.nestedObjects
            if let companionObject = classDecl.companionObject {
                nestedObjects.append(companionObject)
            }
            let (_, classContext, primaryConstructorLocals) = declChecker.makeClassTypeCheckContext(
                classDecl: classDecl,
                symbol: symbol,
                nestedObjects: nestedObjects,
                ctx: context
            )
            registerMembers(
                properties: classDecl.memberProperties,
                functions: { classDecl.memberFunctions },
                nested: { classDecl.nestedClasses + nestedObjects },
                context: classContext,
                initialLocals: primaryConstructorLocals,
                visited: &visited
            )

        case let .interfaceDecl(interfaceDecl):
            guard let symbol = sema.bindings.declSymbols[declarationID] else { return }
            var nestedObjects = interfaceDecl.nestedObjects
            if let companionObject = interfaceDecl.companionObject {
                nestedObjects.append(companionObject)
            }
            let interfaceContext = declChecker.makeInterfaceTypeCheckContext(
                interfaceDecl: interfaceDecl,
                symbol: symbol,
                ctx: context
            )
            registerMembers(
                properties: interfaceDecl.memberProperties,
                functions: { interfaceDecl.memberFunctions },
                nested: { interfaceDecl.nestedClasses + nestedObjects },
                context: interfaceContext,
                initialLocals: [:],
                visited: &visited
            )

        case let .objectDecl(objectDecl):
            guard let symbol = sema.bindings.declSymbols[declarationID] else { return }
            let objectContext = declChecker.makeObjectTypeCheckContext(
                objectDecl: objectDecl,
                symbol: symbol,
                ctx: context
            )
            registerMembers(
                properties: objectDecl.memberProperties,
                functions: { objectDecl.memberFunctions },
                nested: { objectDecl.nestedClasses + objectDecl.nestedObjects },
                context: objectContext,
                initialLocals: [:],
                visited: &visited
            )

        case .propertyDecl, .typeAliasDecl, .enumEntryDecl:
            break
        }
    }

    /// Member properties with inferred types can be resolved on demand while
    /// an expression-bodied function is inferred ahead of source order — the
    /// same contract `typeCheckModule` gives top-level properties, but with
    /// the member's class/object context (and primary-constructor locals so
    /// initializers may read constructor parameters). Only plain initializer
    /// properties register: a getter, setter, or delegate body keeps the
    /// source-order pass so a speculative check against placeholder types
    /// cannot skip the authoritative accessor-body diagnostics.
    func registerInferredMemberProperties(
        _ declIDs: [DeclID],
        context: TypeInferenceContext,
        initialLocals: LocalBindings
    ) {
        for declarationID in declIDs {
            guard case let .propertyDecl(property)? = ast.arena.decl(declarationID),
                  property.type == nil,
                  property.receiverType == nil,
                  property.explicitBackingField == nil,
                  property.getter == nil,
                  property.setter == nil || property.setter?.body == .unit,
                  property.delegateExpression == nil,
                  property.contextReceivers.isEmpty,
                  property.initializer != nil,
                  let symbol = sema.bindings.declSymbols[declarationID]
            else { continue }
            inferredPropertyDeclarations[symbol] = (
                declarationID,
                property,
                context.with(currentDeclSymbol: symbol),
                initialLocals
            )
        }
    }

    private func contextForNestedMember(
        _ declarationID: DeclID,
        parent context: TypeInferenceContext
    ) -> TypeInferenceContext {
        switch ast.arena.decl(declarationID) {
        case let .classDecl(classDecl):
            return context.nestedClassContext(isInner: classDecl.isInner)
        case .interfaceDecl:
            return context.copying(outerReceiverTypes: [])
        default:
            return context
        }
    }

    func registerInferredReturnFunction(
        for declarationID: DeclID,
        context: TypeInferenceContext,
        baseLocals: LocalBindings = [:]
    ) {
        guard case let .funDecl(function)? = ast.arena.decl(declarationID),
              function.returnType == nil,
              case .expr = function.body,
              let symbol = sema.bindings.declSymbols[declarationID]
        else { return }
        inferredReturnFunctions[symbol] = (
            function,
            context.with(currentDeclSymbol: symbol),
            baseLocals
        )
    }

    /// Infer a source function in its declaration's scope before overload
    /// resolution consumes its return type. In particular, a later extension
    /// such as `fun Parser<Char>.string() = map { it.toString() }` must not
    /// contribute the header's `Any` placeholder to an enclosing vararg call.
    func inferFunctionReturnTypesIfNeeded(for candidates: [SymbolID]) {
        for symbol in candidates {
            let startAction = LeanParser.inferredFunctionReturnStart(
                isRegistered: inferredReturnFunctions[symbol] != nil,
                isChecked: checkedInferredReturnFunctions.contains(symbol),
                isChecking: checkingInferredReturnFunctions.contains(symbol),
                isDeferred: deferredInferredReturnFunctions.contains(symbol)
            )
            guard startAction == .eager,
                  let declaration = inferredReturnFunctions[symbol]
            else { continue }
            let checkpoint = diagnostics.checkpoint()
            let nominalDeclsCheckedBefore = localNominalDeclChecks.count
            let signature = sema.symbols.functionSignature(for: symbol)
            declChecker.typeCheckFunctionDecl(
                declaration.function,
                symbol: symbol,
                ctx: declaration.context,
                solver: solver,
                diagnostics: diagnostics,
                baseLocals: declaration.baseLocals
            )
            let errors = diagnostics.diagnostics.dropFirst(checkpoint).filter { $0.severity == .error }
            let probeAction = LeanParser.inferredFunctionReturnProbe(
                hasError: !errors.isEmpty,
                hasRecursiveError: errors.contains { $0.message.hasPrefix("Recursive ") }
            )
            if probeAction == .rollback {
                diagnostics.rollback(to: checkpoint)
                if let signature { sema.symbols.setFunctionSignature(signature, for: symbol) }
                checkedInferredReturnFunctions.remove(symbol)
                deferredInferredReturnFunctions.insert(symbol)
                // The rollback kept symbol bindings for nominal decls checked
                // inside this run; force the retry to re-run their member
                // checks so errors inside them — e.g. in an object literal
                // returned by the function — are not lost with the rollback.
                markLocalNominalRechecks(since: nominalDeclsCheckedBefore)
            }
        }
    }

    func diagnoseRecursiveInferredReturnType(for symbol: SymbolID) {
        let declaration = inferredReturnFunctions[symbol]
        let isRegistered = declaration != nil
        let isChecking = checkingInferredReturnFunctions.contains(symbol)
        let hasDuplicateDiagnostic = isRegistered && isChecking && (declaration.map { declaration in
            diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-INFER" && $0.primaryRange == declaration.function.range
            }
        } ?? false)
        let recursionAction = LeanParser.inferredFunctionReturnRecursion(
            isRegistered: isRegistered,
            isChecking: isChecking,
            hasDuplicateDiagnostic: hasDuplicateDiagnostic
        )
        guard recursionAction != .inactive else { return }
        deferredInferredReturnFunctions.formUnion(checkingInferredReturnFunctions)
        deferredInferredProperties.formUnion(checkingInferredProperties)
        guard recursionAction == .deferAndDiagnose,
              let declaration
        else { return }
        diagnostics.error(
            "KSWIFTK-SEMA-INFER",
            "Recursive return type inference requires an explicit return type.",
            range: declaration.function.range
        )
    }
}
