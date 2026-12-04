extension DataFlowSemaPhase {
    func javaCollectionsParameterTypes(
        _ parameters: [TypeID],
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> [TypeID] {
        guard parameters.count == 1 else { return parameters }
        return [projectJavaCollectionsSignature(
            parameters[0], fqName: fqName, position: .parameter, types: types, interner: interner
        )]
    }

    func javaCollectionsReturnType(
        _ type: TypeID,
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        projectJavaCollectionsSignature(
            type, fqName: fqName, position: .result, types: types, interner: interner
        )
    }

    private func projectJavaCollectionsSignature(
        _ type: TypeID,
        fqName: [InternedString],
        position: LeanParser.JavaCollectionsSignaturePosition,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        guard case let .classType(collection) = types.kind(of: type),
              fqName.count == 4,
              fqName.starts(with: KnownCompilerNames(interner: interner).javaUtilCollectionsPackageFQName)
        else { return type }

        let methodName = interner.resolve(fqName[3])
        let arguments = collection.args.map { argument -> TypeArg in
            let variance: TypeVariance
            switch argument {
            case .invariant: variance = .invariant
            case .out: variance = .out
            case .in: variance = .in
            case .star: return argument
            }
            return argument.mapTypes { argumentType in
                guard LeanParser.javaCollectionsSignatureUsesPlatformType(
                    methodName: methodName,
                    position: position,
                    variance: variance,
                    argumentKind: types.kind(of: argumentType)
                ) else { return argumentType }
                return types.withNullability(.platformType, for: argumentType)
            }
        }
        guard arguments != collection.args else { return type }
        return types.make(.classType(ClassType(
            classSymbol: collection.classSymbol,
            args: arguments,
            enclosingTypeArgs: collection.enclosingTypeArgs,
            nullability: collection.nullability
        )))
    }
}
