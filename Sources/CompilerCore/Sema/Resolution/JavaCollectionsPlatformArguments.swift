extension OverloadResolver {
    func warnJavaCollectionsNullableArguments(
        _ call: CallExpr, expectedType: TypeID?, chosen: SymbolID, ctx: SemaModule
    ) {
        guard let expectedType, case let .classType(expected) = ctx.types.kind(of: expectedType),
              let symbol = ctx.symbols.symbol(chosen),
              let signature = ctx.symbols.functionSignature(for: chosen),
              isJavaCollectionsPlatformSignature(symbol.fqName, signature: signature, ctx: ctx)
        else { return }
        var arguments: [UInt8] = []
        for (explicit, expected) in zip(call.explicitTypeArgs, expected.args) {
            let (projection, expectedType) = javaCollectionsProjectionParts(expected)
            arguments.append(javaCollectionsNullabilityTag(ctx.types.nullability(of: explicit)))
            arguments.append(projection.rawValue)
            arguments.append(javaCollectionsNullabilityTag(expectedType.map(ctx.types.nullability(of:))))
        }
        guard let result = LeanParser.runScan(JavaCollectionsWarningInput(
            arguments: arguments,
            explicitCount: UInt64(call.explicitTypeArgs.count),
            expectedCount: UInt64(expected.args.count)
        )) else {
            preconditionFailure("Lean Java Collections warning policy is unavailable")
        }
        guard result.shouldWarn else { return }
        ctx.diagnostics.warning(
            "KSWIFTK-SEMA-0431",
            "Java type mismatch: a nullable type argument is used where a non-null collection element is expected.",
            range: call.range
        )
    }

    /// Kotlin/JVM 2.3.10 keeps these Java mapped arguments flexible even
    /// when a caller explicitly supplies a nullable type argument.
    func javaCollectionsCall(
        _ call: CallExpr, fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> CallExpr {
        guard isJavaCollectionsPlatformSignature(fqName, signature: signature, ctx: ctx) else { return call }
        return CallExpr(
            range: call.range, calleeName: call.calleeName, args: call.args,
            explicitTypeArgs: call.explicitTypeArgs.map { javaCollectionsFlexibleArgument($0, types: ctx.types) },
            dispatchReceiverTypes: call.dispatchReceiverTypes,
            elvisLhsExpectedTypeHint: call.elvisLhsExpectedTypeHint,
            elvisRhsCallResultTypeHint: call.elvisRhsCallResultTypeHint,
            isOperatorCall: call.isOperatorCall
        )
    }

    func javaCollectionsSubstitution(
        _ substitution: [TypeVarID: TypeID], fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> [TypeVarID: TypeID] {
        guard isJavaCollectionsPlatformSignature(fqName, signature: signature, ctx: ctx) else { return substitution }
        return substitution.mapValues { javaCollectionsFlexibleArgument($0, types: ctx.types) }
    }

    private static let javaCollectionsFlex = JavaCollectionsFlexScalar(resolve: LeanParser.resolveFeatureSymbol)

    private func javaCollectionsFlexibleArgument(_ type: TypeID, types: TypeSystem) -> TypeID {
        let captured = if case let .typeParam(parameter) = types.kind(of: type) {
            parameter.capture != nil
        } else {
            false
        }
        guard let result = Self.javaCollectionsFlex?.call(JavaCollectionsFlexInput(
            nullability: javaCollectionsNullabilityTag(types.nullability(of: type)),
            captured: captured ? 1 : 0
        )) else {
            preconditionFailure("Lean Java Collections argument policy is unavailable")
        }
        return result.shouldFlex == 1 ? types.withNullability(.platformType, for: type) : type
    }

    private func isJavaCollectionsPlatformSignature(
        _ fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> Bool {
        guard fqName.count == 4, let interner = ctx.interner,
              fqName.starts(with: KnownCompilerNames(interner: interner).javaUtilCollectionsPackageFQName),
              case let .classType(result) = ctx.types.kind(of: signature.returnType)
        else { return false }
        var methodAndArguments = Array(interner.resolve(fqName[3]).utf8)
        let methodLength = methodAndArguments.count
        for argument in result.args {
            let (projection, type) = javaCollectionsProjectionParts(argument)
            let parameterNullability: Nullability? = if let type, case let .typeParam(parameter) = ctx.types.kind(of: type) {
                parameter.nullability
            } else {
                nil
            }
            methodAndArguments.append(projection.rawValue)
            methodAndArguments.append(javaCollectionsNullabilityTag(parameterNullability))
        }
        guard let decision = LeanParser.runScan(JavaCollectionsSignatureInput(
            methodAndArguments: methodAndArguments, methodLength: UInt64(methodLength)
        )) else {
            preconditionFailure("Lean Java Collections signature policy is unavailable")
        }
        return decision.isPlatform
    }

    private enum JavaCollectionsProjection: UInt8 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
    }

    private func javaCollectionsProjectionParts(_ argument: TypeArg) -> (JavaCollectionsProjection, TypeID?) {
        switch argument {
        case let .invariant(type): (.invariant, type)
        case let .out(type): (.out, type)
        case let .in(type): (.in, type)
        case .star: (.star, nil)
        }
    }

    private func javaCollectionsNullabilityTag(_ nullability: Nullability?) -> UInt8 {
        switch nullability {
        case .some(.nonNull): 0
        case .some(.nullable): 1
        case .some(.platformType): 2
        case .none: 3
        }
    }
}
