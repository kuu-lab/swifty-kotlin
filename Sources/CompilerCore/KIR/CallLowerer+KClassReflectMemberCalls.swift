/// `properties` also remains here: unlike its `member`/`declaredMember`
/// siblings, it is not a real kotlin-stdlib name, and diff cases rely on
/// being able to freely shadow it with a real user-declared extension.
extension CallLowerer {

    private static let kclassAnyMemberCallees: [String: String] = [
        "sealedSubclasses": "__kk_kclass_sealed_subclasses",
        "constructors": "__kk_kclass_constructors",
        "members": "__kk_kclass_members",
        "nestedClasses": "__kk_kclass_nested_classes",
        "typeParameters": "__kk_kclass_type_parameters",
        "supertypes": "__kk_kclass_supertypes",
        "visibility": "__kk_kclass_visibility",
        "properties": "__kk_kclass_properties",
    ]

    func lowerKClassReifiedTypeNameHint(
        exprID: ExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        lowerReifiedTypeNameHint(
            typeArg: sema.bindings.callBindings[exprID]?.substitutedTypeArguments.first,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func lowerReifiedTypeNameHint(
        typeArg: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let name = typeArg.flatMap { RuntimeTypeCheckToken.qualifiedName(of: $0, sema: sema, interner: interner) }
            ?? typeArg.flatMap { RuntimeTypeCheckToken.simpleName(of: $0, sema: sema, interner: interner) }
            ?? typeArg.map { sema.types.renderType($0) }
            ?? ""
        let internedName = interner.intern(name)
        let result = emitConstant(.stringLiteral(internedName), type: sema.types.stringType, arena: arena, into: &instructions)
        return result
    }

    func emitArrayKClassComponentExpr(
        classRefTargetType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if let element = referenceArrayElementType(classRefTargetType, sema: sema, interner: interner) {
            return runtimeArrayComponentTypeExpr(
                for: element, useReifiedToken: false, context: driver.ctx, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        }
        if case let .typeParam(typeParam) = sema.types.kind(of: classRefTargetType) {
            let ktypeSymbol = SyntheticSymbolScheme.reifiedKTypeSymbol(
                for: typeParam.symbol
            )
            guard let capturedKType = driver.ctx.localValue(for: ktypeSymbol) else {
                return nil
            }
            let component = arena.appendTemporary(type: sema.types.intType)
            instructions.append(.call(
                callee: interner.intern("__kk_ktype_component_descriptor"),
                arguments: [capturedKType], result: component, canThrow: false
            ))
            let element = arena.appendTemporary(type: sema.types.intType)
            instructions.append(.call(
                callee: interner.intern("__kk_array_component_element"),
                arguments: [component], result: element, canThrow: false
            ))
            return element
        }
        return nil
    }

    func shouldLowerKClassReflectionMember(
        _ exprID: ExprID, memberName: String, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        guard Self.kclassMembers.contains(memberName) else { return false }
        if memberName == "isInstance" {
            return isSelectedKClassIsInstance(exprID, sema: sema, interner: interner)
        }
        if memberName == "properties" {
            // Only the unbound compatibility property uses reflection metadata.
            return sema.bindings.callBindings[exprID] == nil
                && sema.bindings.identifierSymbol(for: exprID) == nil
        }
        if memberName == "constructors" {
            // A selected function is not KClass's construction metadata.
            // Keep unbound property reads supported for bootstrap with no stdlib.
            if sema.bindings.callBindings[exprID] != nil { return false }
            if let chosen = sema.bindings.identifierSymbol(for: exprID),
               let property = sema.symbols.symbol(chosen)
            {
                return property.kind == .property
                    && property.fqName == ["kotlin", "reflect", "KClass", "constructors"].map(interner.intern)
            }
        }
        // Reified associated-object lookup has an ordinary extension
        // declaration. Only that selected declaration uses the runtime bridge.
        if memberName == "findAssociatedObject" {
            guard let chosen = sema.bindings.callBindings[exprID]?.chosenCallee,
                  let declaration = sema.symbols.symbol(chosen),
                  declaration.kind == .function
            else { return false }
            return declaration.fqName == ["kotlin", "reflect", "findAssociatedObject"].map(interner.intern)
        }
        // The remaining names denote metadata properties, not functions.
        // A resolved source extension function may deliberately share a
        // property name (e.g. `KClass<*>.simpleName()`). Keep its binding.
        if let chosen = sema.bindings.callBindings[exprID]?.chosenCallee,
           sema.symbols.symbol(chosen)?.kind == .function,
           sema.symbols.isSourceBackedSymbol(chosen),
           !sema.symbols.isSyntheticStubSymbol(chosen),
           sema.symbols.functionSignature(for: chosen)?.receiverType != nil {
            return false
        }
        return true
    }

    func lowerKClassReflectMemberCall(
        _ exprID: ExprID,
        classRefTargetType: TypeID,
        memberName: String,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let intType = sema.types.make(.primitive(.int, .nonNull))
        let stringType = sema.types.stringType

        let tokenExpr: KIRExprID
        if case let .typeParam(typeParam) = sema.types.kind(of: classRefTargetType) {
            tokenExpr = lowerReifiedTypeToken(
                typeParam.symbol, tokenType: intType, arena: arena, instructions: &instructions
            )
        } else {
            let encoded = RuntimeTypeCheckToken.encode(type: classRefTargetType, sema: sema, interner: interner)
            tokenExpr = arena.appendExpr(.intLiteral(encoded), type: intType)
            instructions.append(.constValue(result: tokenExpr, value: .intLiteral(encoded)))
        }

        let nameHintExpr: KIRExprID
        if let name = RuntimeTypeCheckToken.qualifiedName(of: classRefTargetType, sema: sema, interner: interner)
            ?? RuntimeTypeCheckToken.simpleName(of: classRefTargetType, sema: sema, interner: interner) {
            let internedName = interner.intern(name)
            nameHintExpr = arena.appendExpr(.stringLiteral(internedName), type: stringType)
            instructions.append(.constValue(result: nameHintExpr, value: .stringLiteral(internedName)))
        } else {
            nameHintExpr = arena.appendExpr(.intLiteral(0), type: intType)
            instructions.append(.constValue(result: nameHintExpr, value: .intLiteral(0)))
        }

        let kClassFallback = sema.types.makeKClassType(argument: classRefTargetType)
        let kclassExpr = arena.appendTemporary(type: kClassFallback)
        let arrayComponentExpr = emitArrayKClassComponentExpr(
            classRefTargetType: classRefTargetType,
            sema: sema, arena: arena, interner: interner,
            instructions: &instructions
        )
        instructions.append(.call(
            callee: interner.intern(
                arrayComponentExpr == nil ? "__kk_kclass_create" : "__kk_kclass_create_array"
            ),
            arguments: [tokenExpr, nameHintExpr] + (arrayComponentExpr.map { [$0] } ?? []),
            result: kclassExpr,
            canThrow: false
        ))

        // findAnnotation/findAssociatedObject read from the metadata registry,
        // so the metadata must be present even when the class is never
        // constructed.
        emitClassLiteralMetadataRegistration(
            classRefTargetType: classRefTargetType,
            typeTokenExpr: tokenExpr,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )

        return lowerKClassMemberWithArguments(
            exprID, kclassExpr: kclassExpr, memberName: memberName, args: args,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    /// Keep the runtime bridge tied to the declared KClass method. A visible
    /// extension can win when the member's parameter list is not applicable.
    func isSelectedKClassIsInstance(
        _ exprID: ExprID, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        guard let chosen = sema.bindings.callBindings[exprID]?.chosenCallee else { return false }
        return isDeclaredKClassIsInstance(chosen, sema: sema, interner: interner)
    }

    private func isDeclaredKClassIsInstance(
        _ chosen: SymbolID, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        guard let declaration = sema.symbols.symbol(chosen), declaration.kind == .function else { return false }
        return declaration.fqName == ["kotlin", "reflect", "KClass", "isInstance"].map(interner.intern)
    }

    func lowerKClassRuntimeMemberCall(
        _ exprID: ExprID,
        kclassExpr: KIRExprID,
        memberName: String,
        valueArgs: [KIRExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let intType = sema.types.make(.primitive(.int, .nonNull))

        func emitRuntimeCall(
            callee: String,
            arguments: [KIRExprID],
            fallbackType: TypeID,
            canThrow: Bool = false
        ) -> KIRExprID {
            let resultType = sema.bindings.exprTypes[exprID] ?? fallbackType
            let result = arena.appendTemporary(type: resultType)
            instructions.append(.call(callee: interner.intern(callee), arguments: arguments, result: result, canThrow: canThrow))
            return result
        }

        if let callee = Self.kclassAnyMemberCallees[memberName] {
            return emitRuntimeCall(
                callee: callee, arguments: [kclassExpr],
                fallbackType: sema.types.anyType
            )
        }

        switch memberName {
        case "objectInstance":
            return emitRuntimeCall(
                callee: "__kk_kclass_object_instance", arguments: [kclassExpr],
                fallbackType: sema.types.makeNullable(sema.types.anyType), canThrow: true
            )
        case "simpleName":
            return emitRuntimeCall(
                callee: "__kk_kclass_simple_name", arguments: [kclassExpr],
                fallbackType: sema.types.makeNullable(sema.types.stringType)
            )
        case "qualifiedName":
            return emitRuntimeCall(
                callee: "__kk_kclass_qualified_name", arguments: [kclassExpr],
                fallbackType: sema.types.makeNullable(sema.types.stringType)
            )
        case "isInstance":
            return emitRuntimeCall(
                callee: "__kk_kclass_isInstance", arguments: [kclassExpr] + valueArgs,
                fallbackType: sema.types.booleanType
            )
        case "isFinal", "isOpen", "isAbstract", "isSealed", "isData",
             "isInner", "isCompanion", "isFun", "isValue":
            return emitRuntimeCall(
                callee: "__kk_kclass_is_" + memberName.dropFirst(2).lowercased(),
                arguments: [kclassExpr],
                fallbackType: sema.types.booleanType
            )
        case "findAnnotation":
            let searchType = sema.bindings.findAnnotationSearchType(for: exprID)
                .map { sema.types.makeNonNullable($0) }
            let token: KIRExprKind
            if let searchType, case let .typeParam(parameter) = sema.types.kind(of: searchType) {
                token = .symbolRef(SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter.symbol))
            } else {
                token = .intLiteral(searchType.map {
                    RuntimeTypeCheckToken.encode(type: $0, sema: sema, interner: interner)
                } ?? 0)
            }
            let searchToken = emitConstant(token, type: sema.types.intType, arena: arena, into: &instructions)
            return emitRuntimeCall(
                callee: "__kk_kclass_find_annotation_typed",
                arguments: [kclassExpr, searchToken],
                fallbackType: sema.types.anyType, canThrow: true
            )

        case "findAssociatedObject":
            let keyNameExpr = lowerKClassReifiedTypeNameHint(
                exprID: exprID,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            return emitRuntimeCall(
                callee: "__kk_kclass_find_associated_object",
                arguments: [kclassExpr, keyNameExpr],
                fallbackType: sema.types.makeNullable(sema.types.anyType)
            )

        default:
            let result = emitConstant(.intLiteral(0), type: intType, arena: arena, into: &instructions)
            return result
        }
    }

    func lowerKClassVarReflectMemberCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        memberName: String,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let rawKClassExpr = driver.lowerExpr(
            receiverExpr,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        // The selected isInstance route consumes the receiver after evaluating
        // its argument. Retain an earlier mutable KClass local's value.
        let kclassExpr: KIRExprID
        if memberName == "isInstance",
           args.count == 1, args[0].label == nil, !args[0].isSpread,
           !sema.symbols.isRecordingOverloadReads,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           expressionMayMutateState(args[0].expr, ast: ast),
           let symbol = sema.bindings.identifierSymbol(for: receiverExpr),
           driver.ctx.localValue(for: symbol) == rawKClassExpr,
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           driver.ctx.localDeclaredType(for: symbol) == receiverType,
           arena.exprType(rawKClassExpr) == receiverType,
           sema.types.nullability(of: receiverType) == .nonNull,
           { () -> Bool in
               switch sema.types.kind(of: receiverType) {
               case .kClassType: return true
               case let .classType(type): return type.classSymbol == sema.types.kClassInterfaceSymbol
               default: return false
               }
           }(),
           driver.ctx.callableValueInfo(for: rawKClassExpr) == nil,
           arena.callableValueInfo(for: rawKClassExpr) == nil,
           arena.platformNullAssertMessages[rawKClassExpr] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(rawKClassExpr)
        {
            kclassExpr = freezeEvaluationOrderOperand(rawKClassExpr, arena: arena, instructions: &instructions)
        } else {
            kclassExpr = rawKClassExpr
        }

        return lowerKClassMemberWithArguments(
            exprID, kclassExpr: kclassExpr, memberName: memberName, args: args,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func lowerKClassMemberWithArguments(
        _ exprID: ExprID,
        kclassExpr: KIRExprID,
        memberName: String,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let valueArgs: [KIRExprID] = memberName == "isInstance"
            ? args.map {
                driver.lowerExpr(
                    $0.expr,
                    ast: ast, sema: sema, arena: arena, interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            }
            : []

        return lowerKClassRuntimeMemberCall(
            exprID,
            kclassExpr: kclassExpr,
            memberName: memberName,
            valueArgs: valueArgs,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func emitClassLiteralMetadataRegistration(
        classRefTargetType: TypeID,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        memo: ReflectionRegistrationMemo? = nil
    ) {
        let memo = memo ?? ReflectionRegistrationMemo()
        guard let classType = resolveClassType(classRefTargetType, sema: sema) else { return }
        appendTypeAncestryRegistrations(
            rootSymbol: classType.classSymbol,
            visited: &memo.typeEdgeNodes,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        guard !memo.registeredClasses.contains(classType.classSymbol) else { return }
        var visitedClassSymbols = memo.registeredClasses
        defer { memo.registeredClasses = visitedClassSymbols }
        emitClassLiteralMetadataRegistrationImpl(
            classRefTargetType: classRefTargetType,
            typeTokenExpr: typeTokenExpr,
            visitedClassSymbols: &visitedClassSymbols,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func emitClassLiteralMetadataRegistrationImpl(
        classRefTargetType: TypeID,
        typeTokenExpr: KIRExprID,
        visitedClassSymbols: inout Set<SymbolID>,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let classType = resolveClassType(classRefTargetType, sema: sema) else {
            return
        }
        let classSymbol = classType.classSymbol
        let actions = requireLeanResult(LeanKClassAncestorRegistrationPlanner.plan(
            root: classSymbol,
            mode: .fullVisit,
            initialVisited: visitedClassSymbols,
            sema: sema,
            interner: interner
        ))
        executeLeanKClassAncestorRegistrationPlan(
            actions,
            rootSymbol: classSymbol,
            rootType: classRefTargetType,
            rootTokenExpr: typeTokenExpr,
            visitedClassSymbols: &visitedClassSymbols,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func emitJavaClassDeclaredMethodsRegistration(
        for classSymbol: SymbolID,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let owner = sema.symbols.symbol(classSymbol) else { return }
        let intType = sema.types.intType
        let stringType = sema.types.stringType

        func javaTypeName(_ type: TypeID) -> String {
            switch sema.types.kind(of: type) {
            case .error, .any:
                return "java.lang.Object"
            case .unit, .platformUnit:
                return "void"
            case .nullableUnit:
                return "kotlin.Unit"
            case .nothing:
                return "java.lang.Void"
            case .stringStruct:
                return "java.lang.String"
            case let .primitive(primitive, _):
                return javaReflectionName(of: primitive)
            case let .classType(classType):
                guard let typeSymbol = sema.symbols.symbol(classType.classSymbol) else {
                    return "java.lang.Object"
                }
                let name = RuntimeTypeCheckToken.reflectionQualifiedName(
                    of: typeSymbol, sema: sema, interner: interner
                )
                return name == "kotlin.RuntimeException" ? "java.lang.RuntimeException" : name
            case .typeParam, .intersection:
                return "java.lang.Object"
            case let .functionType(functionType):
                let arity = functionType.contextReceivers.count
                    + (functionType.receiver == nil ? 0 : 1)
                    + functionType.params.count
                let prefix = functionType.isSuspend ? "kotlin.coroutines.SuspendFunction" : "kotlin.jvm.functions.Function"
                return "\(prefix)\(arity)"
            case .kClassType:
                return "kotlin.reflect.KClass"
            }
        }

        func descriptor(parameterTypes: [TypeID], returnType: TypeID) -> String {
            javaMemberDescriptor(
                parameterTypes: parameterTypes,
                returnType: returnType,
                returnName: javaTypeName(returnType),
                sema: sema, interner: interner
            )
        }

        func register(name: String, signature: String, flags: Int64 = 0) {
            let internedName = interner.intern(name)
            let nameExpr = emitConstant(.stringLiteral(internedName), type: stringType, arena: arena, into: &instructions)

            let internedSignature = interner.intern(signature)
            let signatureExpr = emitConstant(.stringLiteral(internedSignature), type: stringType, arena: arena, into: &instructions)

            let flagsExpr = emitConstant(.intLiteral(flags), type: intType, arena: arena, into: &instructions)

            instructions.append(.call(
                callee: interner.intern("__kk_java_class_register_declared_method"),
                arguments: [typeTokenExpr, nameExpr, signatureExpr, flagsExpr],
                result: arena.appendTemporary(type: intType),
                canThrow: false
            ))
        }

        func javaMethodVisibilityFlags(for child: SemanticSymbol) -> Int64 {
            child.visibility == .public || child.visibility == .internal ? 2 : 0
        }

        for childID in sema.symbols.declaredChildren(of: owner.id) {
            guard let child = sema.symbols.symbol(childID),
                  !EnumPropertyHelperNames.isGeneratedHelper(child, symbols: sema.symbols, interner: interner)
            else { continue }
            switch child.kind {
            case .function:
                guard let signature = sema.symbols.functionSignature(for: childID) else { continue }
                let visibilityFlags = javaMethodVisibilityFlags(for: child)
                register(
                    name: interner.resolve(child.name),
                    signature: descriptor(parameterTypes: signature.parameterTypes, returnType: signature.returnType),
                    flags: visibilityFlags
                )
            case .property:
                guard let propertyType = sema.symbols.propertyType(for: childID) else { continue }
                let visibilityFlags = javaMethodVisibilityFlags(for: child)
                let propertyName = interner.resolve(child.name)
                let getterName: String
                if propertyName.hasPrefix("is"),
                   propertyName.dropFirst(2).first?.isUppercase == true
                {
                    getterName = propertyName
                } else if let first = propertyName.first {
                    getterName = "get" + String(first).uppercased() + propertyName.dropFirst()
                } else {
                    getterName = "get"
                }
                register(
                    name: getterName,
                    signature: descriptor(parameterTypes: [], returnType: propertyType),
                    flags: visibilityFlags
                )

                let hasRuntimePropertyAnnotation = sema.symbols.annotations(for: childID).contains { annotation in
                    annotation.useSiteTarget == nil
                        && resolvedAnnotationRetention(annotation, symbols: sema.symbols, interner: interner) != .source
                }
                if hasRuntimePropertyAnnotation {
                    register(
                        name: "\(getterName)$annotations",
                        signature: descriptor(parameterTypes: [], returnType: sema.types.unitType),
                        flags: visibilityFlags | 1
                    )
                }
            default:
                continue
            }
        }
    }

    func emitClassTypeParameterMetadataRegistration(
        for classSymbol: SymbolID,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let intType = sema.types.intType
        let parameterSymbols = sema.types.nominalTypeParameterSymbols(for: classSymbol)
        let variances = sema.types.nominalTypeParameterVariances(for: classSymbol)
        for (index, parameterSymbol) in parameterSymbols.enumerated() {
            guard let parameter = sema.symbols.symbol(parameterSymbol) else { continue }
            let name = interner.resolve(parameter.name)
            let nameLiteral = interner.intern(name)
            let indexExpr = arena.appendExpr(.intLiteral(Int64(index)), type: intType)
            let identity = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: parameterSymbol,
                sema: sema,
                interner: interner
            )
            let identityExpr = arena.appendExpr(.intLiteral(identity), type: intType)
            let nameExpr = arena.appendExpr(.stringLiteral(nameLiteral), type: intType)
            let varianceOrdinal: Int64
            if variances.indices.contains(index) {
                switch variances[index] {
                case .invariant: varianceOrdinal = 0
                case .in: varianceOrdinal = 1
                case .out: varianceOrdinal = 2
                }
            } else {
                varianceOrdinal = 0
            }
            let varianceExpr = arena.appendExpr(.intLiteral(varianceOrdinal), type: intType)
            let isReifiedOrdinal: Int64 = sema.symbols.symbol(parameterSymbol)?.flags.contains(.reifiedTypeParameter) == true
                ? 1 : 0
            let isReified = arena.appendExpr(.intLiteral(isReifiedOrdinal), type: intType)
            let declaredBounds = sema.symbols.typeParameterUpperBounds(for: parameterSymbol)
            let upperBounds = declaredBounds.isEmpty ? [sema.types.nullableAnyType] : declaredBounds
            let upperBoundTypes = upperBounds.map { bound in
                driver.lowerKTypeExpr(
                    for: bound,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions,
                    registerClassMetadata: false
                )
            }
            let upperBoundsExpr = makeReflectionArgumentList(
                upperBoundTypes,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            instructions.append(contentsOf: [
                .constValue(result: indexExpr, value: .intLiteral(Int64(index))),
                .constValue(result: identityExpr, value: .intLiteral(identity)),
                .constValue(result: nameExpr, value: .stringLiteral(nameLiteral)),
                .constValue(result: varianceExpr, value: .intLiteral(varianceOrdinal)),
                .constValue(result: isReified, value: .intLiteral(isReifiedOrdinal)),
            ])
            instructions.append(.call(
                callee: interner.intern("__kk_kclass_register_type_parameter"),
                arguments: [typeTokenExpr, indexExpr, identityExpr, nameExpr, varianceExpr, isReified, upperBoundsExpr],
                result: arena.appendTemporary(type: intType),
                canThrow: false
            ))
        }
    }

    private func javaMemberDescriptor(
        parameterTypes: [TypeID],
        returnType: @autoclosure () -> TypeID,
        returnName: @autoclosure () -> String,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        let parameterTokens = parameterTypes.map { type in
            String(RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: interner)
                & ~RuntimeTypeCheckToken.nullableFlag)
        }
        let returnToken = RuntimeTypeCheckToken.encode(type: returnType(), sema: sema, interner: interner)
            & ~RuntimeTypeCheckToken.nullableFlag
        return "\(parameterTokens.joined(separator: ","))|\(returnToken)|\(returnName())"
    }

    func emitClassEnclosingMetadataRegistration(
        for classSymbol: SymbolID,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let intType = sema.types.intType
        let classInfo = sema.symbols.symbol(classSymbol)
        let nominalKinds: Set<SymbolKind> = [.class, .interface, .object, .enumClass, .annotationClass]
        let directOwner = sema.symbols.parentSymbol(for: classSymbol)
        let isLocalOrAnonymous = sema.symbols.isLocalDeclSynthetic(classSymbol)
            || sema.symbols.isObjectLiteralSynthetic(classSymbol)

        func lexicallyContainingSymbol(matching predicate: (SemanticSymbol) -> Bool) -> SemanticSymbol? {
            guard let classRange = classInfo?.declSite else { return nil }

            func isOrderedBefore(_ lhs: (SemanticSymbol, Int), _ rhs: (SemanticSymbol, Int)) -> Bool {
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                if lhs.0.kind != rhs.0.kind {
                    if lhs.0.kind == .constructor { return true }
                    if rhs.0.kind == .constructor { return false }
                }
                return lhs.0.id.rawValue < rhs.0.id.rawValue
            }

            var best: (SemanticSymbol, Int)?
            for candidate in sema.symbols.allSymbols() {
                guard candidate.id != classSymbol,
                      sema.symbols.parentSymbol(for: candidate.id) != classSymbol,
                      predicate(candidate),
                      let candidateRange = candidate.declSite,
                      candidateRange.contains(classRange)
                else {
                    continue
                }
                let entry = (candidate, candidateRange.end.offset - candidateRange.start.offset)
                if let current = best, !isOrderedBefore(entry, current) {
                    continue
                }
                best = entry
            }
            return best?.0
        }

        func namedEnclosingClass() -> (symbol: SemanticSymbol, isDirect: Bool)? {
            if sema.types.nominalFunctionInterfaceShape(of: classSymbol) != nil {
                return nil
            }
            var owner = directOwner
            var isDirect = true
            while let candidate = owner, let info = sema.symbols.symbol(candidate) {
                if nominalKinds.contains(info.kind) { return (info, isDirect) }
                isDirect = false
                owner = sema.symbols.parentSymbol(for: candidate)
            }
            guard let fqName = classInfo?.fqName, fqName.count > 1 else { return nil }
            for end in stride(from: fqName.count - 1, through: 1, by: -1) {
                let prefix = Array(fqName.prefix(end))
                if let candidate = sema.symbols.lookup(fqName: prefix),
                   let info = sema.symbols.symbol(candidate),
                   nominalKinds.contains(info.kind) {
                    return (info, false)
                }
            }
            return nil
        }

        let namedOwner = namedEnclosingClass()
        let namedEnclosingClassName = namedOwner
            .map { $0.symbol.fqName.map(interner.resolve).joined(separator: ".") }
        var enclosingClassName = namedEnclosingClassName
        if enclosingClassName == nil, isLocalOrAnonymous {
            enclosingClassName = lexicallyContainingSymbol(matching: { nominalKinds.contains($0.kind) })?.fqName
                .map(interner.resolve).joined(separator: ".")
        }
        if enclosingClassName == nil,
           let fileID = sema.symbols.sourceFileID(for: classSymbol) ?? classInfo?.declSite?.start.file {
            enclosingClassName = driver.ctx.lambdaEnclosingClassNamesByFileID[fileID]
        }

        let declaringClassName: String?
        if isLocalOrAnonymous {
            declaringClassName = nil
        } else if !sema.symbols.isRecordingOverloadReads,
                  namedOwner?.isDirect == true
        {
            // The direct nominal owner needs no lazy parent or FQN lookup.
            // Keep the second traversal for all other paths and recorders.
            declaringClassName = namedEnclosingClassName
        } else {
            declaringClassName = namedEnclosingClass()
                .map { $0.symbol.fqName.map(interner.resolve).joined(separator: ".") }
        }

        var enclosingMember: SemanticSymbol?
        var currentOwner = directOwner
        while let owner = currentOwner, let ownerInfo = sema.symbols.symbol(owner) {
            if ownerInfo.kind == .function || ownerInfo.kind == .constructor {
                let parentKind = sema.symbols.parentSymbol(for: owner)
                    .flatMap { sema.symbols.symbol($0)?.kind }
                if parentKind.map({ nominalKinds.contains($0) || $0 == .package }) ?? true {
                    enclosingMember = ownerInfo
                    break
                }
            } else if ownerInfo.kind == .property {
                break
            }
            currentOwner = sema.symbols.parentSymbol(for: owner)
        }
        if enclosingMember == nil, isLocalOrAnonymous {
            enclosingMember = lexicallyContainingSymbol(matching: {
                ($0.kind == .function || $0.kind == .constructor)
                    && !EnumPropertyHelperNames.isGeneratedHelper($0, symbols: sema.symbols, interner: interner)
            })
        }

        var memberMetadata: (kind: Int64, name: String, signature: String)? = nil
        if let enclosingMember {
            if enclosingMember.kind == .constructor {
                var parameterTypes = sema.symbols.functionSignature(for: enclosingMember.id)?.parameterTypes ?? []
                let constructorOwner = sema.symbols.parentSymbol(for: enclosingMember.id)
                    .flatMap(sema.symbols.symbol)
                if constructorOwner?.kind == .enumClass {
                    parameterTypes = [sema.types.stringType, sema.types.intType] + parameterTypes
                }
                let memberSignature = javaMemberDescriptor(
                    parameterTypes: parameterTypes,
                    returnType: sema.symbols.parentSymbol(for: enclosingMember.id)
                        .map { sema.types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull))) }
                        ?? sema.types.anyType,
                    returnName: sema.symbols.parentSymbol(for: enclosingMember.id)
                        .flatMap { sema.symbols.symbol($0)?.fqName.map(interner.resolve).joined(separator: ".") }
                        ?? enclosingClassName
                        ?? "java.lang.Object",
                    sema: sema, interner: interner
                )
                memberMetadata = (2, "<init>", memberSignature)
            } else if let signature = sema.symbols.functionSignature(for: enclosingMember.id) {
                let memberName = interner.resolve(enclosingMember.name)
                var parameterTypes = signature.contextParameterTypes
                if let receiverType = signature.receiverType {
                    parameterTypes.append(receiverType)
                }
                parameterTypes.append(contentsOf: signature.parameterTypes)
                let memberSignature = javaMemberDescriptor(
                    parameterTypes: parameterTypes,
                    returnType: signature.returnType,
                    returnName: javaReflectionTypeName(signature.returnType, sema: sema, interner: interner),
                    sema: sema, interner: interner
                )
                memberMetadata = (1, memberName, memberSignature)
            }
        }

        func stringExpression(_ value: String?) -> KIRExprID {
            guard let value else {
                let zero = emitConstant(.intLiteral(0), type: intType, arena: arena, into: &instructions)
                return zero
            }
            let literal = interner.intern(value)
            let expression = emitConstant(.stringLiteral(literal), type: intType, arena: arena, into: &instructions)
            return expression
        }

        let enclosingClassExpr = stringExpression(enclosingClassName)
        let declaringClassExpr = stringExpression(declaringClassName)
        let memberKind = memberMetadata?.kind ?? 0
        let memberKindExpr = emitConstant(.intLiteral(memberKind), type: intType, arena: arena, into: &instructions)
        let memberNameExpr = stringExpression(memberMetadata?.name)
        let memberSignatureExpr = stringExpression(memberMetadata?.signature)
        instructions.append(.call(
            callee: interner.intern("__kk_kclass_register_enclosing_metadata"),
            arguments: [
                typeTokenExpr,
                enclosingClassExpr,
                declaringClassExpr,
                memberKindExpr,
                memberNameExpr,
                memberSignatureExpr,
            ],
            result: arena.appendTemporary(type: intType),
            canThrow: false
        ))
    }

    private func javaReflectionName(of primitive: PrimitiveType) -> String {
        [.uint, .ulong, .ubyte, .ushort].contains(primitive) ? "kotlin." + primitive.kotlinName : primitive.rawValue
    }

    private func javaReflectionTypeName(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        switch sema.types.kind(of: type) {
        case .unit, .platformUnit: return "void"
        case .nullableUnit: return "kotlin.Unit"
        case .nothing: return "java.lang.Void"
        case .stringStruct: return "java.lang.String"
        case let .primitive(primitive, _):
            return javaReflectionName(of: primitive)
        case let .classType(classType):
            return sema.symbols.symbol(classType.classSymbol)
                .map { RuntimeTypeCheckToken.reflectionQualifiedName(of: $0, sema: sema, interner: interner) }
                ?? "java.lang.Object"
        case .error, .any, .intersection, .typeParam, .functionType, .kClassType:
            return "java.lang.Object"
        }
    }

    func emitJavaClassDeclaredFieldsRegistration(
        for classSymbol: SymbolID,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let owner = sema.symbols.symbol(classSymbol), owner.kind == .enumClass else { return }

        let intType = sema.types.intType
        let stringType = sema.types.stringType
        for fieldSymbol in sema.symbols.children(ofFQName: owner.fqName) {
            guard let field = sema.symbols.symbol(fieldSymbol),
                  sema.symbols.enumOwnerSymbol(for: field) == classSymbol
            else {
                continue
            }

            let fieldName = interner.resolve(field.name)
            let fieldNameInterned = interner.intern(fieldName)
            let fieldNameExpr = emitConstant(.stringLiteral(fieldNameInterned), type: stringType, arena: arena, into: &instructions)
            instructions.append(.call(
                callee: interner.intern("__kk_java_class_register_declared_field"),
                arguments: [typeTokenExpr, fieldNameExpr],
                result: arena.appendTemporary(type: intType),
                canThrow: false
            ))

            emitRuntimeAnnotationRegistration(
                annotations: sema.symbols.annotations(for: fieldSymbol),
                keyArguments: [typeTokenExpr, fieldNameExpr],
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions,
                registrationCallee: "__kk_java_field_register_single_annotation",
                factoryRegistrationCallee: "__kk_java_field_register_annotation_factory"
            )
        }
    }

    func emitTransitiveSupertypeKClassMetadataRegistrations(
        for classSymbol: SymbolID,
        visitedClassSymbols: inout Set<SymbolID>,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let actions = requireLeanResult(LeanKClassAncestorRegistrationPlanner.plan(
            root: classSymbol,
            mode: .transitiveOnly,
            initialVisited: visitedClassSymbols,
            sema: sema,
            interner: interner
        ))
        executeLeanKClassAncestorRegistrationPlan(
            actions,
            rootSymbol: classSymbol,
            rootType: nil,
            rootTokenExpr: nil,
            visitedClassSymbols: &visitedClassSymbols,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    /// member-call lowering fires for both forms. Without the `.classType` arm,
    /// reflection members invoked on a `val k: KClass<T>` variable fall through
    /// to a regular call and emit an undefined `_<member>` symbol at link time.
    func isKClassReceiverType(_ receiverType: TypeID, sema: SemaModule, interner: StringInterner) -> Bool {
        let nonNull = sema.types.makeNonNullable(receiverType)
        if case .kClassType = sema.types.kind(of: nonNull) {
            return true
        }
        guard let (classType, symbol) = resolveClassTypeSymbol(nonNull, sema: sema) else {
            return false
        }
        if let kClassSymbol = sema.types.kClassInterfaceSymbol, classType.classSymbol == kClassSymbol {
            return true
        }
        let kClassFQName = [
            interner.intern("kotlin"),
            interner.intern("reflect"),
            interner.intern("KClass"),
        ]
        let kClassName = interner.intern("KClass")
        return symbol.fqName == kClassFQName
            || (symbol.name == kClassName && symbol.fqName.isEmpty)
    }

    /// member calls on them (e.g. `with(k) { isInstance(v) }`) must reach the
    /// runtime bridges directly. Without this remap the call binds to the
    /// abstract member stub and silently returns the default value.
    func runtimeBackedKClassMemberCallee(
        chosenCallee: SymbolID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        guard isDeclaredKClassIsInstance(chosenCallee, sema: sema, interner: interner),
              isKClassReceiverType(receiverType, sema: sema, interner: interner)
        else {
            return nil
        }
        return interner.intern("__kk_kclass_isInstance")
    }
}
