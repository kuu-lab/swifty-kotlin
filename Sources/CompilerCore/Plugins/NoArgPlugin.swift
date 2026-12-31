struct NoArgPlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.noarg"

    /// Runs post-inheritance: the superclass zero-argument constructor check
    /// needs `directSupertypes`, which `bindInheritanceEdges` only populates
    /// after the pre-inheritance plugin hook.
    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext) {
        let triggers = Set(context.pluginConfig.optionValues(for: id, key: "annotation"))
        guard !triggers.isEmpty else { return }
        let runsInitializers = context.pluginConfig
            .optionValues(for: id, key: "invokeInitializers")
            .contains { $0 == "true" }
        let symbols = context.symbols
        let interner = context.interner
        let initName = interner.intern("<init>")
        for symbol in symbols.allSymbols() {
            guard symbol.kind == .class,
                  !symbol.flags.contains(.importedLibrary),
                  !symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.precomputedStdlibSynthetic),
                  !symbol.flags.contains(.innerClass),
                  !symbol.flags.contains(.expectDeclaration),
                  !symbol.flags.contains(.valueType),
                  hasTriggerAnnotation(symbol.id, triggers: triggers, symbols: symbols)
            else { continue }
            generateNoArgConstructor(
                for: symbol,
                runsInitializers: runsInitializers,
                initName: initName,
                context: context
            )
        }
    }

    private func hasTriggerAnnotation(
        _ symbolID: SymbolID,
        triggers: Set<String>,
        symbols: SymbolTable
    ) -> Bool {
        symbols.annotations(for: symbolID).contains { triggers.contains($0.annotationFQName) }
    }

    private func generateNoArgConstructor(
        for classSymbol: SemanticSymbol,
        runsInitializers: Bool,
        initName: InternedString,
        context: CompilerPluginSemaContext
    ) {
        let symbols = context.symbols
        let classID = classSymbol.id
        let ctorFQName = classSymbol.fqName + [initName]

        let existingCtors = symbols.lookupAll(fqName: ctorFQName).filter {
            symbols.symbol($0)?.kind == .constructor
                && symbols.parentSymbol(for: $0) == classID
        }
        let constructors = existingCtors.compactMap { ctor
            -> (parameterCount: UInt64, defaultFlags: [Bool], isPrimary: Bool)? in
            guard let signature = symbols.functionSignature(for: ctor) else { return nil }
            return (
                parameterCount: UInt64(signature.parameterTypes.count),
                defaultFlags: signature.valueParameterHasDefaultValues,
                isPrimary: symbols.symbol(ctor)?.declSite == classSymbol.declSite
            )
        }
        if requireLeanResult(LeanParser.noArgShouldSkip(constructors: constructors)) { return }

        var superCtor: SymbolID? = nil
        var supertypeTypeArguments: [TypeArg] = []
        if let edge = Self.superclassEdge(of: classID, symbols: symbols) {
            let superclassSymbol = edge.superclass
            supertypeTypeArguments = edge.typeArguments
            let superclassInfo = symbols.symbol(superclassSymbol)
            let candidates = superclassInfo.map { info in
                symbols.lookupAll(fqName: info.fqName + [initName]).compactMap { ctor
                    -> (id: SymbolID, signature: FunctionSignature)? in
                    guard symbols.symbol(ctor)?.kind == .constructor,
                          symbols.parentSymbol(for: ctor) == superclassSymbol,
                          let signature = symbols.functionSignature(for: ctor)
                    else { return nil }
                    return (ctor, signature)
                }
            } ?? []
            let signatures = candidates.map {
                (arity: $0.signature.parameterTypes.count,
                 defaultFlags: $0.signature.valueParameterHasDefaultValues)
            }
            let isEnum = superclassInfo?.kind == .enumClass
            let plan = requireLeanResult(LeanParser.noArgSuperConstructor(candidates: signatures, isEnum: isEnum))
            switch plan {
            case let .delegate(index):
                superCtor = candidates[index].id
            case .implicitEnumSuper:
                break
            case .missingSuper:
                context.diagnostics.error(
                    "KSWIFTK-SEMA-0483",
                    "zero-argument constructor was not found in the superclass.",
                    range: classSymbol.declSite
                )
                return
            }
        }

        Self.defineHiddenConstructor(
            for: classSymbol, ctorFQName: ctorFQName, delegatingTo: superCtor,
            superTypeArguments: supertypeTypeArguments, runsInitializers: runsInitializers,
            context: context
        )
    }

    /// Expect edges key `supertypeTypeArgs` under the expect symbol;
    /// the constructor lives on the linked actual declaration.
    static func superclassEdge(of classID: SymbolID, symbols: SymbolTable)
        -> (superclass: SymbolID, typeArguments: [TypeArg])?
    {
        guard let edgeSupertype = symbols.directSupertypes(for: classID).first(where: {
            let kind = symbols.symbol($0)?.kind
            return kind == .class || kind == .enumClass
        }) else { return nil }
        var superclassSymbol = edgeSupertype
        if let actual = symbols.actualSymbol(for: edgeSupertype),
           let edgeKind = symbols.symbol(edgeSupertype)?.kind,
           symbols.symbol(actual)?.kind == edgeKind
        {
            superclassSymbol = actual
        }
        let arguments = symbols.supertypeTypeArgs(for: classID, supertype: edgeSupertype)
        return (superclassSymbol, arguments.isEmpty
            ? symbols.supertypeTypeArgs(for: classID, supertype: superclassSymbol) : arguments)
    }

    /// Both plugin entry points synthesize the same Kotlin-hidden constructor;
    /// their superclass constructor selection policies are intentionally separate.
    static func defineHiddenConstructor(
        for classSymbol: SemanticSymbol, ctorFQName: [InternedString], delegatingTo superCtor: SymbolID?,
        superTypeArguments supertypeTypeArguments: [TypeArg], runsInitializers: Bool,
        context: CompilerPluginSemaContext
    ) {
        let classID = classSymbol.id
        let symbols = context.symbols
        let types = context.types
        let ownTypeParams = types.nominalTypeParameterSymbols(for: classID)
        let enclosingTypeParams = types.enclosingTypeParameterSymbols(for: classID)
        let typeParamSymbols = enclosingTypeParams + ownTypeParams
        let selfArgs: (own: [TypeArg], enclosing: [TypeArg]) = (
            own: ownTypeParams.map {
                .invariant(types.make(.typeParam(TypeParamType(symbol: $0))))
            },
            enclosing: enclosingTypeParams.map {
                .invariant(types.make(.typeParam(TypeParamType(symbol: $0))))
            }
        )
        let classType = types.make(.classType(ClassType(
            classSymbol: classID,
            args: selfArgs.own,
            enclosingTypeArgs: selfArgs.enclosing,
            nullability: .nonNull
        )))

        // kotlinc always emits the generated constructor as public, even when
        // the primary constructor is private — frameworks instantiate it
        // reflectively.
        let ctorSymbol = symbols.define(
            kind: .constructor,
            name: classSymbol.name,
            fqName: ctorFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(classID, for: ctorSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: classType,
                parameterTypes: [],
                returnType: classType,
                valueParameterSymbols: [],
                typeParameterSymbols: typeParamSymbols,
                classTypeParameterCount: typeParamSymbols.count
            ),
            for: ctorSymbol
        )
        if let superCtor {
            // The bare `super()` call instantiates the superclass with the
            // type arguments written on the class's supertype edge, so the
            // callee's class type parameters substitute from
            // `supertypeTypeArgs` — the same source
            // `constructorSuperclassType` uses for secondary `super(...)`.
            let substitutedTypeArguments = supertypeTypeArguments.map { arg -> TypeID in
                switch arg {
                case let .invariant(type), let .in(type), let .out(type):
                    return type
                case .star:
                    return types.anyType
                }
            }
            context.bindings.bindConstructorDelegationCall(
                ctorSymbol,
                binding: CallBinding(
                    chosenCallee: superCtor,
                    substitutedTypeArguments: substitutedTypeArguments,
                    parameterMapping: [:]
                )
            )
        }
        // HIDDEN deprecation keeps the constructor out of Kotlin overload
        // resolution while Java/reflection can still reach it — the same
        // role `@Deprecated(HIDDEN)` plays on kotlinc's no-arg output.
        symbols.setAnnotations(
            [MetadataAnnotationRecord(
                annotationFQName: "kotlin.Deprecated",
                arguments: ["level=HIDDEN"]
            )],
            for: ctorSymbol
        )
        context.sema.pluginGeneratedConstructors[ctorSymbol] = PluginGeneratedConstructorInfo(
            runsInitializers: runsInitializers
        )
    }
}
