enum ExtensionFunctionTypeSupport {
    private enum ClassifierKind: UInt8 {
        case other
        case functionType
        case negativeArity
        case functionN
    }

    private enum ContextArgumentKind: UInt8 {
        case absent
        case missing
        case invalid
        case count
    }

    private enum Outcome: UInt8 {
        case unchanged
        case normalize
        case missingContextCount
        case invalidContextCount
        case requiresFunctionN
        case contextCountExceedsArity
        case wrongArgumentCount
        case missingReceiver
        case extensionOnFunctionZero
    }

    static func normalizeAnnotatedType(
        baseType: TypeID,
        annotations: [AnnotationNode],
        file: ASTFile?,
        sourceManager: SourceManager?,
        lexicalOwners: [[InternedString]] = [],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine?,
        range: SourceRange? = nil
    ) -> TypeID {
        guard let file else { return baseType }
        var hasExtensionFunctionType = false
        var contextAnnotation: AnnotationNode?
        for annotation in annotations {
            guard let id = resolveAnnotationSymbol(
                named: annotation.name, in: file, symbols: symbols, interner: interner,
                types: types, lexicalEnclosingFQNames: lexicalOwners, allowGlobalShortNameFallback: false
            ), let declaration = symbols.symbol(id) else { continue }
            let ownerFile = symbols.sourceFileID(for: id) ?? declaration.declSite?.start.file
            guard symbols.isImportedStdlibSymbol(id)
                || ownerFile.flatMap({ sourceManager?.origin(of: $0)?.isBundledStdlib }) == true
            else { continue }
            switch declaration.fqName.map(interner.resolve) {
            case ["kotlin", "ExtensionFunctionType"]:
                hasExtensionFunctionType = true
            case ["kotlin", KnownCompilerAnnotation.contextFunctionTypeParams.simpleName]:
                contextAnnotation = annotation
            default:
                continue
            }
        }
        guard hasExtensionFunctionType || contextAnnotation != nil else {
            return baseType
        }
        let (contextKind, contextCount) = contextArgument(contextAnnotation)
        let classifierKind: ClassifierKind
        let arity: Int
        let classType: ClassType?
        switch types.kind(of: baseType) {
        case .functionType:
            classifierKind = .functionType
            arity = 0
            classType = nil
        case let .classType(resolvedClass):
            classType = resolvedClass
            if let symbol = symbols.symbol(resolvedClass.classSymbol),
               let parsedArity = functionArity(of: symbol, interner: interner)
            {
                classifierKind = parsedArity < 0 ? .negativeArity : .functionN
                arity = parsedArity
            } else {
                classifierKind = .other
                arity = 0
            }
        default:
            classifierKind = .other
            arity = 0
            classType = nil
        }

        let typeArgs = classType?.args.compactMap { $0.projectionComponents.type } ?? []
        let input = AnnotatedFunctionTypeInput(
            hasExtension: hasExtensionFunctionType,
            contextKind: contextKind.rawValue,
            contextCount: contextCount,
            classifierKind: classifierKind.rawValue,
            arity: UInt64(exactly: arity) ?? 0,
            argumentCount: UInt64(typeArgs.count)
        )
        guard let plan = LeanParser.runWordBatch([input])?.first,
              let outcome = Outcome(rawValue: plan.outcome)
        else {
            preconditionFailure("Lean annotated function type normalization did not return a valid decision")
        }

        let message: String
        switch outcome {
        case .unchanged:
            return baseType
        case .normalize:
            guard let classType else {
                preconditionFailure("Lean annotated function type normalization requires a class type")
            }
            let returnIndex = Int(plan.returnIndex)
            return types.make(.functionType(FunctionType(
                contextReceivers: Array(typeArgs[..<Int(plan.contextEnd)]),
                receiver: plan.receiverIndex == .max ? nil : typeArgs[Int(plan.receiverIndex)],
                params: Array(typeArgs[Int(plan.parameterStart)..<returnIndex]),
                returnType: typeArgs[returnIndex],
                isSuspend: false,
                nullability: classType.nullability
            )))
        case .missingContextCount:
            message = "ContextFunctionTypeParams requires a non-negative count argument."
        case .invalidContextCount:
            message = "ContextFunctionTypeParams count must be a non-negative Int literal."
        case .requiresFunctionN, .wrongArgumentCount:
            let detail = outcome == .requiresFunctionN
                ? "requires a FunctionN type."
                : "requires Function\(arity) to have exactly \(UInt64(arity) + 1) type arguments."
            message = functionTypeAnnotationMessage(
                hasExtensionFunctionType: hasExtensionFunctionType,
                hasContextFunctionTypeParams: contextAnnotation != nil,
                detail: detail
            )
        case .contextCountExceedsArity:
            message = "ContextFunctionTypeParams count \(contextCount) exceeds Function\(arity) arity."
        case .missingReceiver:
            message = "ExtensionFunctionType requires a receiver type after ContextFunctionTypeParams context receivers."
        case .extensionOnFunctionZero:
            message = "ExtensionFunctionType requires a receiver type and cannot be applied to Function0."
        }
        let code = plan.isContextDiagnostic ? "KSWIFTK-SEMA-CONTEXT-FN-TYPE" : "KSWIFTK-SEMA-EXTFN-TYPE"
        diagnostics?.error(code, message, range: range)
        return types.errorType
    }

    private static func contextArgument(_ annotation: AnnotationNode?) -> (ContextArgumentKind, UInt64) {
        guard let annotation else { return (.absent, 0) }
        guard let argument = annotation.arguments.first else { return (.missing, 0) }
        guard let count = Int(SemaAnnotationArgument.value(argument)), let word = UInt64(exactly: count) else {
            return (.invalid, 0)
        }
        return (.count, word)
    }

    private static func functionTypeAnnotationMessage(
        hasExtensionFunctionType: Bool,
        hasContextFunctionTypeParams: Bool,
        detail: String
    ) -> String {
        switch (hasExtensionFunctionType, hasContextFunctionTypeParams) {
        case (true, true):
            "ContextFunctionTypeParams with ExtensionFunctionType \(detail)"
        case (true, false):
            "ExtensionFunctionType \(detail)"
        case (false, true):
            "ContextFunctionTypeParams \(detail)"
        case (false, false):
            "Function type annotation \(detail)"
        }
    }

    private static func functionArity(of symbol: SemanticSymbol, interner: StringInterner) -> Int? {
        let name = symbol.fqName.last.map(interner.resolve) ?? interner.resolve(symbol.name)
        guard name.hasPrefix("Function"),
              let arity = Int(name.dropFirst("Function".count))
        else {
            return nil
        }
        return arity
    }
}
