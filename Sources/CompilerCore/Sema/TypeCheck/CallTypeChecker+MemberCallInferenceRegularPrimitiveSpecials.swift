// swiftlint:disable function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func primitiveCompareToCandidateMatches(
        _ candidate: SymbolID,
        calleeName: InternedString,
        receiverType: TypeID,
        argTypes: [TypeID],
        sema: SemaModule
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: driver.interner)
        let receiver = sema.types.makeNonNullable(receiverType)
        let isUnsignedReceiver = sema.types.isUnsigned(receiver)
        guard calleeName == knownNames.compareTo,
              receiver == sema.types.byteType || receiver == sema.types.shortType || isUnsignedReceiver,
              sema.symbols.parentSymbol(for: candidate) == sema.types.comparableInterfaceSymbol
        else {
            return true
        }
        guard argTypes.count == 1 else { return false }
        if isUnsignedReceiver {
            switch sema.types.kind(of: argTypes[0]) {
            case .primitive(.ubyte, .nonNull), .primitive(.ushort, .nonNull),
                 .primitive(.uint, .nonNull), .primitive(.ulong, .nonNull),
                 .nothing(.nonNull):
                return true
            default:
                return false
            }
        }
        switch sema.types.kind(of: argTypes[0]) {
        case .primitive(.byte, .nonNull), .primitive(.short, .nonNull),
             .primitive(.int, .nonNull), .primitive(.long, .nonNull),
             .primitive(.float, .nonNull), .primitive(.double, .nonNull),
             .nothing(.nonNull):
            return true
        default:
            return false
        }
    }

    /// Older archives and bare bootstrap tests have no Kotlin flooring
    /// declarations. Once a public default-imported extension is present,
    /// ordinary applicability and scope selection must own the entire call.
    private func hasDeclaredKotlinFlooringExtension(
        _ request: MemberCallInferenceRequest, receiverType: TypeID
    ) -> Bool {
        request.sema.symbols.lookupAll(fqName: [request.knownNames.kotlin, request.calleeName]).contains { candidate in
            guard let symbol = request.sema.symbols.symbol(candidate), symbol.visibility == .public,
                  request.sema.symbols.isSourceBackedSymbol(candidate),
                  !request.sema.symbols.isSyntheticStubSymbol(candidate)
            else { return false }
            return request.sema.symbols.functionSignature(for: candidate)?.receiverType == receiverType
        }
    }

    /// Retained Char.plus(String) and flooring operators each have one
    /// required, non-vararg parameter named other. Use the ordinary mapper when
    /// labels/spread syntax need checking, without creating a fake symbol.
    private func retainedOtherArgumentMaps(
        _ request: MemberCallInferenceRequest, argumentType: TypeID
    ) -> Bool {
        guard request.args.count == 1, let argument = request.args.first else { return false }
        if argument.label == nil, !argument.isSpread { return true }
        let callArg = CallArg.source(
            argument, type: argumentType, callRange: request.range, ast: request.ctx.ast
        )
        return switch OverloadResolver.mapArgumentShape(
            names: [request.interner.intern("other")], hasDefaults: [false],
            isVararg: [false], isCallableParameter: { _ in false },
            callArgs: [callArg], isCallableArgument: { _ in false }
        ) {
        case .success: true
        default: false
        }
    }

    func tryInferRegularMemberCallPrimitiveSpecials(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        argTypes: [TypeID],
        locals: inout LocalBindings,
        enforceInfixEligibility: Bool = true
    ) -> TypeID? {
        if enforceInfixEligibility, request.ctx.ast.arena.isInfixCall(request.id) {
            return nil
        }
        if request.args.count == 1 {
            let intType = request.sema.types.make(.primitive(.int, .nonNull))
            let longType = request.sema.types.make(.primitive(.long, .nonNull))
            let uintType = request.sema.types.make(.primitive(.uint, .nonNull))
            let ulongType = request.sema.types.make(.primitive(.ulong, .nonNull))
            let floatType = request.sema.types.make(.primitive(.float, .nonNull))
            let doubleType = request.sema.types.make(.primitive(.double, .nonNull))
            let ubyteType = request.sema.types.make(.primitive(.ubyte, .nonNull))
            let ushortType = request.sema.types.make(.primitive(.ushort, .nonNull))
            let byteType = request.sema.types.byteType
            let shortType = request.sema.types.shortType
            let charType = request.sema.types.charType
            let receiverForCheck = request.safeCall
                ? request.sema.types.makeNonNullable(lookupReceiverType)
                : lookupReceiverType
            if request.calleeName == request.knownNames.compareTo,
               case .nothing(.nonNull) = request.sema.types.kind(of: argTypes[0]),
               receiverForCheck == byteType || receiverForCheck == shortType
                   || receiverForCheck == intType || receiverForCheck == longType
                   || receiverForCheck == floatType || receiverForCheck == doubleType
            {
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0003",
                    "Ambiguous overload resolution.",
                    range: request.range
                )
                request.sema.bindings.bindExprType(request.id, type: request.sema.types.errorType)
                return request.sema.types.errorType
            }
            let rawRhsType = argTypes[0]
            let isSmallUnsigned = { (t: TypeID) -> Bool in t == ubyteType || t == ushortType }
            let isUnsignedInteger = { (t: TypeID) -> Bool in
                t == uintType || t == ulongType || isSmallUnsigned(t)
            }
            let isSignedInteger = { (t: TypeID) -> Bool in
                t == intType || t == longType || t == byteType || t == shortType
            }
            let isFloating = { (t: TypeID) -> Bool in
                t == floatType || t == doubleType
            }
            let isNonNullNothingOperand = {
                if case .nothing(.nonNull) = request.sema.types.kind(of: rawRhsType) {
                    return true
                }
                return false
            }()
            let arithmeticOp: BinaryOp? = switch request.calleeName {
            case request.knownNames.plus: .add
            case request.knownNames.minus: .subtract
            case request.knownNames.times: .multiply
            case request.knownNames.div: .divide
            case request.knownNames.rem: .modulo
            default: nil
            }
            if let arithmeticOp,
               driver.exprChecker.hasInvalidBuiltinCharArithmetic(
                   op: arithmeticOp, lhs: receiverForCheck, rhs: rawRhsType, sema: request.sema
               )
            {
                return nil
            }
            switch request.calleeName {
            case request.knownNames.plus:
                if receiverForCheck == charType, request.sema.types.isString(rawRhsType),
                   driver.exprChecker.collectScopedOperatorExtensionCandidates(
                       names: [request.calleeName], receiverType: receiverForCheck, argumentType: rawRhsType, ctx: request.ctx
                   ).isEmpty
                {
                    guard retainedOtherArgumentMaps(request, argumentType: rawRhsType) else { return nil }
                    let resultType = request.sema.types.stringType
                    let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
                    request.sema.bindings.bindExprType(request.id, type: finalType)
                    return finalType
                }
            case request.knownNames.floorDiv:
                if hasDeclaredKotlinFlooringExtension(request, receiverType: receiverForCheck) {
                    return nil
                }
                if hasUserFloorDivExtension(
                    request, lookupReceiverType: lookupReceiverType, argTypes: argTypes, locals: locals
                ) {
                    return tryBindShadowedExtensionCallFallback(
                        request,
                        receiverType: receiverType,
                        lookupReceiverType: lookupReceiverType,
                        memberLookupType: lookupReceiverType,
                        argTypes: argTypes,
                        isClassNameReceiver: false,
                        isSuperCall: false,
                        locals: &locals
                    )
                }
                guard retainedOtherArgumentMaps(request, argumentType: rawRhsType) else { return nil }
                let resultType: TypeID? = if isNonNullNothingOperand {
                    if isSignedInteger(receiverForCheck) {
                        receiverForCheck == longType ? longType : intType
                    } else if isUnsignedInteger(receiverForCheck) {
                        receiverForCheck == ulongType ? ulongType : uintType
                    } else {
                        nil
                    }
                } else if isSignedInteger(receiverForCheck), isSignedInteger(rawRhsType) {
                    receiverForCheck == longType || rawRhsType == longType ? longType : intType
                } else if isUnsignedInteger(receiverForCheck), isUnsignedInteger(rawRhsType) {
                    receiverForCheck == ulongType || rawRhsType == ulongType ? ulongType : uintType
                } else {
                    nil
                }
                if let resultType {
                    let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
                    request.sema.bindings.bindExprType(request.id, type: finalType)
                    return finalType
                }
            case request.knownNames.mod:
                if hasDeclaredKotlinFlooringExtension(request, receiverType: receiverForCheck) {
                    return nil
                }
                guard retainedOtherArgumentMaps(request, argumentType: rawRhsType) else { return nil }
                let resultType: TypeID? = if isNonNullNothingOperand {
                    if isSignedInteger(receiverForCheck) {
                        intType
                    } else if isUnsignedInteger(receiverForCheck) {
                        uintType
                    } else if isFloating(receiverForCheck) {
                        doubleType
                    } else {
                        nil
                    }
                } else if isFloating(receiverForCheck), isFloating(rawRhsType) {
                    receiverForCheck == doubleType || rawRhsType == doubleType ? doubleType : floatType
                } else if (isSignedInteger(receiverForCheck) && isSignedInteger(rawRhsType))
                    || (isUnsignedInteger(receiverForCheck) && isUnsignedInteger(rawRhsType)) {
                    // The integral remainder has the divisor's declared width.
                    rawRhsType
                } else {
                    nil
                }
                if let resultType {
                    let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
                    request.sema.bindings.bindExprType(request.id, type: finalType)
                    return finalType
                }
            default:
                break
            }
        }

        if request.args.isEmpty {
            let intType = request.sema.types.make(.primitive(.int, .nonNull))
            let longType = request.sema.types.make(.primitive(.long, .nonNull))
            let uintType = request.sema.types.make(.primitive(.uint, .nonNull))
            let ulongType = request.sema.types.make(.primitive(.ulong, .nonNull))
            let ubyteType = request.sema.types.ubyteType
            let ushortType = request.sema.types.ushortType
            let byteType = request.sema.types.byteType
            let shortType = request.sema.types.shortType
            let floatType = request.sema.types.make(.primitive(.float, .nonNull))
            let doubleType = request.sema.types.make(.primitive(.double, .nonNull))
            let receiverForCheck = request.safeCall
                ? request.sema.types.makeNonNullable(lookupReceiverType)
                : lookupReceiverType
            let (targetType, matches): (TypeID, Bool) = switch request.calleeName {
            case request.knownNames.toInt: (intType, receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == ushortType || receiverForCheck == longType)
            case request.knownNames.toUInt: (uintType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == ubyteType || receiverForCheck == ushortType || receiverForCheck == ulongType || receiverForCheck == byteType || receiverForCheck == shortType)
            case request.knownNames.toLong: (longType, receiverForCheck == intType || receiverForCheck == uintType || receiverForCheck == ubyteType || receiverForCheck == ushortType || receiverForCheck == ulongType)
            case request.knownNames.toULong: (ulongType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == ubyteType || receiverForCheck == ushortType || receiverForCheck == uintType || receiverForCheck == byteType || receiverForCheck == shortType)
            case request.knownNames.toFloat: (floatType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == ushortType)
            case request.knownNames.toDouble: (doubleType, receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == ushortType)
            case request.knownNames.toByte: (byteType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == ushortType || receiverForCheck == shortType)
            case request.knownNames.toShort: (shortType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == ushortType)
            case request.knownNames.toUByte: (request.sema.types.ubyteType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ushortType || receiverForCheck == byteType || receiverForCheck == shortType)
            case request.knownNames.toUShort: (request.sema.types.ushortType, receiverForCheck == intType || receiverForCheck == longType || receiverForCheck == uintType || receiverForCheck == ulongType || receiverForCheck == ubyteType || receiverForCheck == byteType || receiverForCheck == shortType)
            case request.knownNames.toChar: {
                // Bare primitive declarations now own their deprecation and ABI.
                // Keep the authored source-extension route until its ordinary
                // member priority is represented without a synthetic duplicate.
                let narrow = receiverForCheck == byteType || receiverForCheck == shortType
                let ownsDeclaration = narrow && driver.helpers.collectMemberFunctionCandidates(
                    named: request.calleeName, receiverType: receiverForCheck,
                    sema: request.sema, interner: request.interner
                ).contains { candidate in
                    guard request.sema.symbols.symbol(candidate)?.flags.contains(.compilerDefinedMember) == true,
                          request.sema.symbols.externalLinkName(for: candidate) == "kk_int_to_char",
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.receiverType == receiverForCheck,
                          signature.parameterTypes.isEmpty,
                          signature.returnType == request.sema.types.charType
                    else { return false }
                    let annotations = request.sema.symbols.annotations(for: candidate)
                    return annotations.contains { KnownCompilerAnnotation.deprecated.matches($0.annotationFQName) }
                        && annotations.contains { KnownCompilerAnnotation.deprecatedSinceKotlin.matches($0.annotationFQName) }
                }
                return (request.sema.types.charType, narrow && !ownsDeclaration)
            }()
            default: (request.sema.types.errorType, false)
            }
            if matches {
                let finalType = request.safeCall ? request.sema.types.makeNullable(targetType) : targetType
                let deprecatedCallee = driver.helpers.checkBuiltinDeprecation(
                    calleeName: request.calleeName,
                    receiverType: receiverForCheck,
                    sema: request.sema,
                    interner: request.interner,
                    range: request.range,
                    diagnostics: request.ctx.sema.diagnostics
                )
                // KUU-3763: Byte/Short.toChar() has no entry in the KIR
                // conversion tables, so an unbound call fell back to a
                // same-named inline candidate and died in the inliner
                // (KSWIFTK-INL-0001). Binding the bundled deprecated decl
                // emits a real call, which a @Suppress('DEPRECATION_ERROR')
                // site can still execute.
                if let deprecatedCallee {
                    request.sema.bindings.bindCall(request.id, binding: CallBinding(
                        chosenCallee: deprecatedCallee,
                        substitutedTypeArguments: [],
                        parameterMapping: [:]
                    ))
                }
                request.sema.bindings.bindExprType(request.id, type: finalType)
                return finalType
            }
        }
        return nil
    }
}
