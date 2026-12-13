extension LambdaLowerer {
    func emitLambdaEnclosingClassMetadata(
        exprID: ExprID,
        value: KIRExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let fileID = ast.arena.exprRange(exprID)?.start.file,
              let enclosingClassName = driver.ctx.lambdaEnclosingClassNamesByFileID[fileID]
        else {
            return
        }

        let name = interner.intern(enclosingClassName)
        let nameExpr = arena.appendExpr(.stringLiteral(name), type: sema.types.stringType)
        instructions.append(.constValue(result: nameExpr, value: .stringLiteral(name)))
        instructions.append(.call(
            callee: interner.intern("__kk_function_set_enclosing_class"),
            arguments: [value, nameExpr],
            result: nil,
            canThrow: false
        ))
    }

    func emitFunctionDescription(
        value: KIRExprID,
        description: String,
        identity: Bool,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let text = interner.intern(description)
        let textExpr = arena.appendExpr(.stringLiteral(text), type: sema.types.stringType)
        instructions.append(.constValue(result: textExpr, value: .stringLiteral(text)))
        let flag: Int64 = identity ? 1 : 0
        let flagExpr = arena.appendExpr(.intLiteral(flag), type: sema.types.intType)
        instructions.append(.constValue(result: flagExpr, value: .intLiteral(flag)))
        instructions.append(.call(
            callee: interner.intern("__kk_function_set_description"),
            arguments: [value, textExpr, flagExpr],
            result: nil,
            canThrow: false
        ))
    }

    func functionReferenceDescription(
        name: InternedString,
        type: TypeID,
        targetSymbol: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        let functionType: FunctionType? = if case let .functionType(function) = sema.types.kind(of: type) {
            function
        } else {
            nil
        }
        let signature = targetSymbol.flatMap { sema.symbols.functionSignature(for: $0) }
        let targetInfo = targetSymbol.flatMap { sema.symbols.symbol($0) }
        let parentSymbol = targetSymbol.flatMap { sema.symbols.parentSymbol(for: $0) }
        let ownerReceiverTypeName = parentSymbol.flatMap { owner -> String? in
            guard let symbol = sema.symbols.symbol(owner),
                  symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass
            else { return nil }
            return reflectionTypeName(
                sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull))),
                sema: sema,
                interner: interner
            )
        }
        let innerConstructorOuterTypeName = parentSymbol.flatMap { owner -> String? in
            guard sema.symbols.symbol(owner)?.flags.contains(.innerClass) == true,
                  let outerClass = sema.symbols.parentSymbol(for: owner)
            else { return nil }
            return reflectionTypeName(
                sema.types.make(.classType(ClassType(classSymbol: outerClass, args: [], nullability: .nonNull))),
                sema: sema,
                interner: interner
            )
        }
        return LeanParser.renderFunctionReferenceDescription(
            name: interner.resolve(name),
            targetKind: targetInfo.map {
                $0.kind == .constructor ? .constructor : .other
            } ?? .missing,
            targetIsMemberExtension: targetInfo?.flags.contains(.memberExtension) == true,
            callableType: functionType.map {
                LeanFunctionTypeDescriptionFacts(
                    parameterTypeNames: $0.params.map { reflectionTypeName($0, sema: sema, interner: interner) },
                    returnTypeName: reflectionTypeName($0.returnType, sema: sema, interner: interner),
                    isSuspend: $0.isSuspend
                )
            },
            signature: signature.map {
                LeanFunctionSignatureDescriptionFacts(
                    receiverTypeName: $0.receiverType.map { reflectionTypeName($0, sema: sema, interner: interner) },
                    parameterTypeNames: $0.parameterTypes.map { reflectionTypeName($0, sema: sema, interner: interner) },
                    returnTypeName: reflectionTypeName($0.returnType, sema: sema, interner: interner)
                )
            },
            ownerReceiverTypeName: ownerReceiverTypeName,
            innerConstructorOuterTypeName: innerConstructorOuterTypeName
        )
    }

    func propertyReferenceDescription(
        memberName: InternedString,
        propertySymbol: SymbolID?,
        isMutable: Bool,
        returnType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        let ownerInfo = propertySymbol
            .flatMap { sema.symbols.parentSymbol(for: $0) }
            .flatMap { sema.symbols.symbol($0) }
        let ownerKind: LeanPropertyReferenceOwnerKind = if let ownerInfo {
            switch ownerInfo.kind {
            case .class: .class
            case .interface: .interface
            case .object: .object
            case .enumClass: .enumClass
            case .annotationClass: .annotationClass
            default: .other
            }
        } else {
            .none
        }
        let ownerQualifiedName = ownerInfo?.fqName.map { interner.resolve($0) }.joined(separator: ".") ?? ""
        let extensionReceiverTypeName = propertySymbol
            .flatMap { sema.symbols.extensionPropertyReceiverType(for: $0) }
            .map { reflectionTypeName($0, sema: sema, interner: interner) }
        return LeanParser.renderPropertyReferenceDescription(
            memberName: interner.resolve(memberName),
            isMutable: isMutable,
            returnTypeName: reflectionTypeName(returnType, sema: sema, interner: interner),
            hasPropertySymbol: propertySymbol != nil,
            ownerKind: ownerKind,
            ownerQualifiedName: ownerQualifiedName,
            extensionReceiverTypeName: extensionReceiverTypeName
        )
    }

    func functionTypeDescription(
        _ function: FunctionType,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        let params = function.params
            .map { reflectionTypeName($0, sema: sema, interner: interner) }
            .joined(separator: ", ")
        let receiver = function.receiver
            .map { reflectionTypeName($0, sema: sema, interner: interner) + "." } ?? ""
        let prefix = function.isSuspend ? "suspend " : ""
        let result = reflectionTypeName(function.returnType, sema: sema, interner: interner)
        return "\(prefix)\(receiver)(\(params)) -> \(result)"
    }

    private func reflectionTypeName(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> String {
        let suffix = sema.types.nullability(of: type) == .nullable ? "?" : ""
        switch sema.types.kind(of: type) {
        case let .classType(cls):
            let base = RuntimeTypeCheckToken.qualifiedName(of: type, sema: sema, interner: interner)
                ?? sema.types.displayName(of: type, symbols: sema.symbols, interner: interner)
            let args = cls.args.map { arg -> String in
                switch arg {
                case let .invariant(t): reflectionTypeName(t, sema: sema, interner: interner)
                case let .in(t): "in " + reflectionTypeName(t, sema: sema, interner: interner)
                case let .out(t): "out " + reflectionTypeName(t, sema: sema, interner: interner)
                case .star: "*"
                }
            }
            return base + (args.isEmpty ? "" : "<" + args.joined(separator: ", ") + ">") + suffix
        case .typeParam:
            return sema.types.displayName(of: type, symbols: sema.symbols, interner: interner)
        case let .functionType(fn):
            let params = fn.params.map { reflectionTypeName($0, sema: sema, interner: interner) }.joined(separator: ", ")
            let receiver = fn.receiver.map { reflectionTypeName($0, sema: sema, interner: interner) + "." } ?? ""
            let text = (fn.isSuspend ? "suspend " : "") + receiver + "(\(params)) -> " + reflectionTypeName(fn.returnType, sema: sema, interner: interner)
            return suffix.isEmpty ? text : "(\(text))?"
        default:
            return (RuntimeTypeCheckToken.qualifiedName(of: type, sema: sema, interner: interner)
                ?? sema.types.displayName(of: sema.types.makeNonNullable(type), symbols: sema.symbols, interner: interner)) + suffix
        }
    }
}
