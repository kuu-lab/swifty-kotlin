extension CallTypeChecker {
    func tryInferClassRefMemberCall(
        _ id: ExprID,
        receiverID: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        range: SourceRange,
        ctx: TypeInferenceContext,
        expectedType: TypeID?,
        locals: inout LocalBindings
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        guard case let .callableRef(_, refMember, _) = ast.arena.expr(receiverID),
              refMember == knownNames.className
        else {
            return nil
        }

        let receiverType = driver.inferExpr(receiverID, ctx: ctx, locals: &locals)
        guard let classRefTargetType = sema.bindings.classRefTargetType(for: receiverID) else {
            return nil
        }

        guard let member = KClassMemberCallPolicy.Member.resolve(calleeName, knownNames: knownNames) else {
            if calleeName == knownNames.findAssociatedObjectName {
                return bindKClassFindAssociatedObjectCall(
                    id,
                    args: args,
                    explicitTypeArgs: explicitTypeArgs,
                    range: range,
                    ctx: ctx,
                    locals: &locals
                )
            }
            return nil
        }
        guard let plan = KClassMemberCallPolicy.plan(
            receiver: .classLiteral,
            member: member,
            argumentCount: args.count,
            projection: .invariant,
            receiverNonNull: true,
            diagnostics: sema.diagnostics,
            range: range
        ) else { return nil }

        switch plan.action {
        case .java:
            guard !ast.arena.isExplicitCall(id) else { return nil }
            let javaTypeArgument = javaClassTypeArgument(
                from: classRefTargetType,
                sema: sema,
                interner: interner
            )
            return bindKClassJavaPropertyAccess(
                id,
                typeArgument: javaTypeArgument,
                sema: sema,
                interner: interner
            )
        case .js:
            let jsTypeArgument = javaClassTypeArgument(
                from: classRefTargetType,
                sema: sema,
                interner: interner
            )
            return bindKClassJsPropertyAccess(
                id,
                typeArgument: jsTypeArgument,
                sema: sema,
                interner: interner
            )
        case .javaClass:
            let javaTypeArgument = javaClassTypeArgument(
                from: classRefTargetType,
                sema: sema,
                interner: interner
            )
            return bindKClassJavaClassPropertyAccess(
                id,
                typeArgument: javaTypeArgument,
                sema: sema,
                interner: interner
            )
        case .objectInstance, .sealedSubclasses, .constructors:
            return bindKClassNativeProperty(
                id, action: plan.action, name: calleeName, argument: classRefTargetType, sema: sema, interner: interner
            )
        // KSP-496: `properties` (unlike memberProperties/declaredMemberProperties)
        // stays a compiler special case — it isn't a real kotlin-stdlib name, and
        // Tests/SharedFixtures/Kotlin/kclass_interface_handles.kt relies on freely shadowing
        // it with a real user-declared extension for kotlinc portability.
        case .properties:
            if !ast.arena.isExplicitCall(id),
               let extensionType = resolveExtensionPropertyGetter(
                   id: id,
                   calleeName: calleeName,
                   range: range,
                   receiverType: receiverType,
                   expectedType: expectedType,
                   ctx: ctx
               ) {
                return extensionType
            }
            let listType = makeSyntheticListType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: sema.types.anyType
            )
            sema.bindings.markCollectionExpr(id)
            sema.bindings.bindExprType(id, type: listType)
            return listType
        case .ordinary, .isInstance:
            break
        }
        return nil
    }

    func tryInferKClassReceiverMemberCall(
        _ id: ExprID,
        receiverType: TypeID,
        calleeName: InternedString,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        range: SourceRange,
        ctx: TypeInferenceContext,
        expectedType: TypeID?,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        guard let kClassArgumentType = kClassReceiverArgumentType(receiverType, sema: sema, interner: interner) else {
            return nil
        }

        guard let member = KClassMemberCallPolicy.Member.resolve(calleeName, knownNames: knownNames) else {
            if calleeName == knownNames.findAssociatedObjectName {
                return bindKClassFindAssociatedObjectCall(
                    id,
                    args: args,
                    explicitTypeArgs: explicitTypeArgs,
                    range: range,
                    ctx: ctx,
                    locals: &locals
                )
            }
            return nil
        }
        guard let plan = KClassMemberCallPolicy.plan(
            receiver: .value,
            member: member,
            argumentCount: args.count,
            projection: kClassReceiverProjection(receiverType, sema: sema),
            receiverNonNull: sema.types.nullability(of: receiverType) == .nonNull,
            diagnostics: sema.diagnostics,
            range: range
        ) else { return nil }

        switch plan.action {
        case .isInstance:
            guard let kClassSymbol = sema.types.kClassInterfaceSymbol,
                  let owner = sema.symbols.symbol(kClassSymbol),
                  let functionSymbol = sema.symbols.lookup(fqName: owner.fqName + [calleeName])
            else { return nil }
            for argument in args {
                _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
            }
            sema.bindings.bindCall(
                id,
                binding: CallBinding(
                    chosenCallee: functionSymbol,
                    substitutedTypeArguments: [],
                    parameterMapping: [0: 0]
                )
            )
            sema.bindings.bindCallableTarget(id, target: .symbol(functionSymbol))
            sema.bindings.bindExprType(id, type: sema.types.booleanType)
            return sema.types.booleanType
        case .objectInstance, .sealedSubclasses, .constructors:
            let argumentType = plan.argumentType == .any ? sema.types.anyType : kClassArgumentType
            return bindKClassNativeProperty(
                id, action: plan.action, name: calleeName, argument: argumentType, sema: sema, interner: interner
            )
        case .java:
            guard !ctx.ast.arena.isExplicitCall(id) else { return nil }
            return bindKClassJavaPropertyAccess(
                id,
                typeArgument: kClassArgumentType,
                sema: sema,
                interner: interner
            )
        case .js:
            return bindKClassJsPropertyAccess(
                id,
                typeArgument: kClassArgumentType,
                sema: sema,
                interner: interner
            )
        case .javaClass:
            return bindKClassJavaClassPropertyAccess(
                id,
                typeArgument: kClassArgumentType,
                sema: sema,
                interner: interner
            )
        case .properties:
            if !ctx.ast.arena.isExplicitCall(id),
               let extensionType = resolveExtensionPropertyGetter(
                   id: id,
                   calleeName: calleeName,
                   range: range,
                   receiverType: receiverType,
                   expectedType: expectedType,
                   ctx: ctx
               ) {
                return extensionType
            }
            let listType = makeSyntheticListType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: sema.types.anyType
            )
            sema.bindings.markCollectionExpr(id)
            sema.bindings.bindExprType(id, type: listType)
            return listType
        case .ordinary:
            break
        }
        if calleeName == knownNames.findAssociatedObjectName {
            return bindKClassFindAssociatedObjectCall(
                id,
                args: args,
                explicitTypeArgs: explicitTypeArgs,
                range: range,
                ctx: ctx,
                locals: &locals
            )
        }
        return nil
    }

    private func kClassReceiverProjection(_ receiverType: TypeID, sema: SemaModule) -> KClassMemberCallPolicy.Projection {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        if case .kClassType = sema.types.kind(of: nonNullReceiverType) {
            return .invariant
        }
        guard let (classType, _) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema),
              let argument = classType.args.first
        else {
            return .star
        }
        switch argument {
        case .invariant: return .invariant
        case .out: return .covariant
        case .in: return .contravariant
        case .star: return .star
        }
    }

    private func javaClassTypeArgument(
        from classRefTargetType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        guard case let .classType(classType) = sema.types.kind(of: classRefTargetType),
              let targetSymbol = sema.symbols.symbol(classType.classSymbol),
              targetSymbol.fqName.count == 2,
              targetSymbol.fqName.first == interner.intern("kotlin"),
              let builtin = driver.helpers.resolveBuiltinTypeName(
                  targetSymbol.name,
                  nullability: classType.nullability,
                  types: sema.types,
                  interner: interner
              )
        else {
            return classRefTargetType
        }
        return builtin
    }

    private func bindKClassJavaPropertyAccess(
        _ id: ExprID,
        typeArgument: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let classFQName = [
            interner.intern("java"),
            interner.intern("lang"),
            interner.intern("Class"),
        ]
        guard let classSymbol = sema.symbols.lookup(fqName: classFQName) else {
            return nil
        }

        let returnType = sema.types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [.invariant(typeArgument)],
            nullability: .nonNull
        )))
        let propertyFQName = [
            interner.intern("kotlin"),
            interner.intern("jvm"),
            interner.intern("java"),
        ]
        if let propertySymbol = sema.symbols.lookupAll(fqName: propertyFQName).first(where: { symbolID in
            sema.symbols.symbol(symbolID)?.kind == .property
                && sema.symbols.extensionPropertyReceiverType(for: symbolID) != nil
        }) {
            sema.bindings.bindIdentifier(id, symbol: propertySymbol)
            if let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) {
                sema.bindings.bindCall(
                    id,
                    binding: CallBinding(
                        chosenCallee: getterSymbol,
                        substitutedTypeArguments: [typeArgument],
                        parameterMapping: [:]
                    )
                )
                sema.bindings.bindCallableTarget(id, target: .symbol(getterSymbol))
            }
        } else if let functionSymbol = sema.symbols.lookupAll(fqName: propertyFQName).first(where: { symbolID in
            guard sema.symbols.symbol(symbolID)?.kind == .function,
                  let signature = sema.symbols.functionSignature(for: symbolID)
            else { return false }
            return signature.receiverType != nil && signature.parameterTypes.isEmpty
        }) {
            sema.bindings.bindIdentifier(id, symbol: functionSymbol)
            sema.bindings.bindCall(
                id,
                binding: CallBinding(
                    chosenCallee: functionSymbol,
                    substitutedTypeArguments: [typeArgument],
                    parameterMapping: [:]
                )
            )
            sema.bindings.bindCallableTarget(id, target: .symbol(functionSymbol))
        }
        sema.bindings.bindExprType(id, type: returnType)
        return returnType
    }

    private func bindKClassJsPropertyAccess(
        _ id: ExprID,
        typeArgument: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let jsClassFQName = [
            interner.intern("kotlin"),
            interner.intern("js"),
            interner.intern("JsClass"),
        ]
        guard let jsClassSymbol = sema.symbols.lookup(fqName: jsClassFQName) else {
            return nil
        }

        let returnType = sema.types.make(.classType(ClassType(
            classSymbol: jsClassSymbol,
            args: [.invariant(typeArgument)],
            nullability: .nonNull
        )))
        let propertyFQName = [
            interner.intern("kotlin"),
            interner.intern("js"),
            interner.intern("js"),
        ]
        if let propertySymbol = sema.symbols.lookupAll(fqName: propertyFQName).first(where: { symbolID in
            sema.symbols.symbol(symbolID)?.kind == .property
                && sema.symbols.extensionPropertyReceiverType(for: symbolID) != nil
        }) {
            sema.bindings.bindIdentifier(id, symbol: propertySymbol)
            if let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) {
                sema.bindings.bindCall(
                    id,
                    binding: CallBinding(
                        chosenCallee: getterSymbol,
                        substitutedTypeArguments: [typeArgument],
                        parameterMapping: [:]
                    )
                )
                sema.bindings.bindCallableTarget(id, target: .symbol(getterSymbol))
            }
        }
        sema.bindings.bindExprType(id, type: returnType)
        return returnType
    }

    private func bindKClassNativeProperty(
        _ id: ExprID, action: KClassMemberCallPolicy.Action, name: InternedString, argument: TypeID,
        sema: SemaModule, interner: StringInterner
    ) -> TypeID? {
        let result: TypeID
        switch action {
        case .objectInstance:
            result = sema.types.makeNullable(argument)
        case .sealedSubclasses:
            guard let kClassSymbol = sema.types.kClassInterfaceSymbol else { return nil }
            let element = sema.types.make(.classType(ClassType(
                classSymbol: kClassSymbol, args: [.out(argument)], nullability: .nonNull
            )))
            result = makeSyntheticListType(
                symbols: sema.symbols, types: sema.types, interner: interner, elementType: element
            )
        case .constructors:
            guard let function = sema.symbols.lookup(fqName: ["kotlin", "reflect", "KFunction"].map(interner.intern)),
                  let collection = sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection"].map(interner.intern))
            else { return nil }
            let element = sema.types.make(.classType(ClassType(
                classSymbol: function, args: [.invariant(argument)], nullability: .nonNull
            )))
            result = sema.types.make(.classType(ClassType(
                classSymbol: collection, args: [.invariant(element)], nullability: .nonNull
            )))
        case .ordinary, .java, .js, .javaClass, .properties, .isInstance:
            return nil
        }
        if let kClassSymbol = sema.types.kClassInterfaceSymbol,
           let owner = sema.symbols.symbol(kClassSymbol),
           let property = sema.symbols.lookup(fqName: owner.fqName + [name]) {
            sema.bindings.bindIdentifier(id, symbol: property)
        }
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    private func bindKClassJavaClassPropertyAccess(
        _ id: ExprID,
        typeArgument: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let classFQName = [
            interner.intern("java"),
            interner.intern("lang"),
            interner.intern("Class"),
        ]
        guard let classSymbol = sema.symbols.lookup(fqName: classFQName),
              let kClassSymbol = sema.types.kClassInterfaceSymbol
        else {
            return nil
        }

        let kClassType = sema.types.make(.classType(ClassType(
            classSymbol: kClassSymbol,
            args: [.invariant(typeArgument)],
            nullability: .nonNull
        )))
        let returnType = sema.types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [.invariant(kClassType)],
            nullability: .nonNull
        )))
        let propertyFQName = [
            interner.intern("kotlin"),
            interner.intern("jvm"),
            interner.intern("javaClass"),
        ]
        if let propertySymbol = sema.symbols.lookupAll(fqName: propertyFQName).first(where: { symbolID in
            sema.symbols.symbol(symbolID)?.kind == .property
                && sema.symbols.extensionPropertyReceiverType(for: symbolID) != nil
        }) {
            sema.bindings.bindIdentifier(id, symbol: propertySymbol)
            if let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) {
                sema.bindings.bindCall(
                    id,
                    binding: CallBinding(
                        chosenCallee: getterSymbol,
                        substitutedTypeArguments: [typeArgument],
                        parameterMapping: [:]
                    )
                )
                sema.bindings.bindCallableTarget(id, target: .symbol(getterSymbol))
            }
        }
        sema.bindings.bindExprType(id, type: returnType)
        return returnType
    }
}
