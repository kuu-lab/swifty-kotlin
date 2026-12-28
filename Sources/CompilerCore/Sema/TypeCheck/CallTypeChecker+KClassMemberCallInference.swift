extension CallTypeChecker {
    func tryInferClassRefMemberCall(
        _ id: ExprID,
        receiverID: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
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

        return bindKClassMemberAction(
            id,
            action: plan.action,
            argument: classRefTargetType,
            isExplicitCall: ast.arena.isExplicitCall(id),
            calleeName: calleeName,
            receiverType: receiverType,
            range: range,
            expectedType: expectedType,
            ctx: ctx
        )
    }

    func tryInferKClassReceiverMemberCall(
        _ id: ExprID,
        receiverType: TypeID,
        calleeName: InternedString,
        args: [CallArgument],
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

        return bindKClassMemberAction(
            id,
            action: plan.action,
            argument: plan.argumentType == .any ? sema.types.anyType : kClassArgumentType,
            isExplicitCall: ctx.ast.arena.isExplicitCall(id),
            calleeName: calleeName,
            receiverType: receiverType,
            range: range,
            expectedType: expectedType,
            ctx: ctx
        )
    }

    private func bindKClassMemberAction(
        _ id: ExprID,
        action: KClassMemberCallPolicy.Action,
        argument: @autoclosure () -> TypeID,
        isExplicitCall: @autoclosure () -> Bool,
        calleeName: InternedString,
        receiverType: TypeID,
        range: SourceRange,
        expectedType: TypeID?,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        switch action {
        case .constructors where isExplicitCall(),
             .sealedSubclasses where isExplicitCall(),
             .objectInstance where isExplicitCall():
            // An ordinary same-named function may be visible. A property
            // read must not stand in for an explicitly invoked function.
            return nil
        case .objectInstance, .sealedSubclasses, .constructors:
            return bindKClassNativeProperty(
                id, action: action, name: calleeName, argument: argument(), sema: sema, interner: interner
            )
        // KSP-496: `properties` (unlike memberProperties/declaredMemberProperties)
        // stays a compiler special case — it isn't a real kotlin-stdlib name, and
        // Tests/SharedFixtures/Kotlin/kclass_interface_handles.kt relies on freely shadowing
        // it with a real user-declared extension for kotlinc portability.
        case .properties:
            guard !isExplicitCall() else { return nil }
            if let extensionType = resolveExtensionPropertyGetter(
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
        case .ordinary, .java, .javaClass, .js, .isInstance:
            return nil
        }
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
}
