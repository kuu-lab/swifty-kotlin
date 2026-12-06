extension DeclTypeChecker {
    func exposedAnonymousType(_ type: TypeID, symbol: SymbolID, range: SourceRange, ctx: TypeInferenceContext) -> TypeID {
        let sema = ctx.sema
        let ownerIsPrivate = sema.symbols.symbol(symbol)?.visibility == .private
        let rootClassType: ClassType? = if case let .classType(classType) = sema.types.kind(of: type) {
            classType
        } else {
            nil
        }
        let rootResolution = LeanAnonymousExposurePlanner.resolve(
            ownerIsPrivate: ownerIsPrivate,
            isRoot: true,
            classType: rootClassType,
            ctx: ctx
        )
        if case .keepPrivate = rootResolution {
            return type
        }

        func expose(_ id: TypeID, precomputedResolution: LeanAnonymousExposurePlanner.Resolution? = nil) -> TypeID {
            switch sema.types.kind(of: id) {
            case let .functionType(f):
                return sema.types.make(.functionType(FunctionType(contextReceivers: f.contextReceivers.map { expose($0) }, receiver: f.receiver.map { expose($0) }, params: f.params.map { expose($0) }, returnType: expose(f.returnType), isSuspend: f.isSuspend, isCallableReference: f.isCallableReference, nullability: f.nullability, throws: f.throws.map { expose($0) })))
            case let .classType(c):
                let arguments = c.args.map { $0.mapTypes { expose($0) } }
                // An `inner` class carries its enclosing owner's type
                // arguments in `enclosingTypeArgs`; rebuilding the nominal
                // without them erases the capture (`G<T>.It` -> bare `It`)
                // and later member calls fail to bind (KUU-3874).
                let enclosingArguments = c.enclosingTypeArgs.map { $0.mapTypes { expose($0) } }
                let resolution = precomputedResolution ?? LeanAnonymousExposurePlanner.resolve(
                    ownerIsPrivate: false,
                    isRoot: false,
                    classType: c,
                    ctx: ctx
                )
                switch resolution {
                case .keepNominal(let nullability):
                    return sema.types.make(.classType(ClassType(classSymbol: c.classSymbol, args: arguments, enclosingTypeArgs: enclosingArguments, nullability: nullability)))
                case .exposeSupertype(let parent, let nullability):
                    return sema.types.make(.classType(sema.types.classType(
                        for: parent,
                        arguments: sema.symbols.supertypeTypeArgs(for: c.classSymbol, supertype: parent).map { $0.mapTypes { expose($0) } },
                        nullability: nullability
                    )))
                case .exposeAny(let nullability):
                    return nullability == .nonNull ? sema.types.anyType : sema.types.nullableAnyType
                case .rejectMultipleSupertypes:
                    sema.diagnostics.error("KSWIFTK-SEMA-0001", "An exposed anonymous object with multiple supertypes requires an explicit type.", range: range)
                    return sema.types.errorType
                case .keepPrivate, .descend:
                    preconditionFailure("Lean anonymous exposure returned a root-only action for a class node.")
                }
            default: return id
            }
        }
        return expose(type, precomputedResolution: rootResolution)
    }
}
