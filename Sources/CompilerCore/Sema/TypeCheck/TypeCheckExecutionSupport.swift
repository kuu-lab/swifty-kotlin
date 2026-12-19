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

extension DeclTypeChecker {
    func addingCompanionLookupReceiver(
        to context: TypeInferenceContext,
        receiverType: TypeID,
        enabled: Bool
    ) -> TypeInferenceContext {
        guard enabled,
              let owner = driver.helpers.nominalSymbol(
                of: context.sema.types.makeNonNullable(receiverType),
                types: context.sema.types
              )
        else {
            return context
        }

        let symbols = context.sema.symbols
        let receiver = symbols.companionBlockObjectSymbol(for: owner, interner: context.interner)
            ?? symbols.companionObjectSymbol(for: symbols.actualSymbol(for: owner) ?? owner)
            ?? symbols.companionObjectSymbol(for: owner)
        guard let receiver else { return context }
        let companionType = context.sema.types.make(.classType(ClassType(
            classSymbol: receiver,
            args: [],
            nullability: .nonNull
        )))
        let label = symbols.symbol(receiver)?.name ?? context.interner.intern("Companion")
        return context.withOuterReceiver(label: label, type: companionType, symbol: receiver)
    }
}

enum LeanIncrementDecrementInference {
    enum Receiver: UInt8 {
        case builtinNumeric = 0
        case otherPrimitive = 1
        case errorType = 2
        case other = 3
    }

    enum OperatorStatus: UInt8 {
        case pending = 0
        case missing = 1
        case diagnosed = 2
        case incompatibleResult = 3
        case compatibleErrorResult = 4
        case compatibleResult = 5
    }

    enum Action: UInt8 {
        case continueCompoundAssignment = 0
        case resolveOperator = 1
        case applyBuiltinValue = 2
        case applyOperatorValue = 3
        case applyOperatorUnit = 4
        case rejectImmutable = 5
        case rejectMissingOperator = 6
        case rejectOperatorResult = 7
        case emitOperatorDiagnostic = 8
    }

    static func decide(
        receiver: Receiver,
        operatorStatus: OperatorStatus,
        isMutable: Bool,
        returnsValue: Bool
    ) -> Action {
        let input = IncrementDecrementInferenceInput(
            receiver: receiver.rawValue,
            operatorStatus: operatorStatus.rawValue,
            isMutable: isMutable ? 1 : 0,
            returnsValue: returnsValue ? 1 : 0
        )
        guard let result = LeanParser.bindings?.scalars.incrementDecrementInference.call(input),
              let action = Action(rawValue: result.action)
        else {
            preconditionFailure("Lean increment and decrement inference failed")
        }
        return action
    }
}

func nullAssertedOperandType(
    _ operandID: ExprID,
    ctx: TypeInferenceContext,
    locals: LocalBindings
) -> TypeID? {
    let sema = ctx.sema
    guard let operandExpr = ctx.ast.arena.expr(operandID) else { return nil }
    let symbol: SymbolID?
    switch operandExpr {
    case let .nameRef(name, _):
        symbol = locals[name]?.symbol ?? sema.bindings.identifierSymbols[operandID]
    default:
        symbol = nil
    }
    guard let symbol, let declaredType = sema.symbols.propertyType(for: symbol) else {
        return nil
    }
    return sema.types.definitelyNonNullForm(of: declaredType)
}

func resolvePrimitiveArithmeticUpperBound(
    of type: TypeID,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    resolvePrimitiveUpperBound(of: type, arithmetic: true, types: types, symbols: symbols)
}

func resolvePrimitiveValueUpperBound(
    of type: TypeID,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    resolvePrimitiveUpperBound(of: type, arithmetic: false, types: types, symbols: symbols)
}

private enum PrimitiveUpperBoundNodeTag: UInt64 {
    case other = 0
    case nonNullAny = 1
    case primitive = 2
    case intersection = 3
    case capture = 4
    case parameter = 5
}

private enum PrimitiveUpperBoundNullability: UInt8 {
    case nonNull = 0
    case nullable = 1
    case platform = 2

    init(_ nullability: Nullability) {
        switch nullability {
        case .nonNull: self = .nonNull
        case .nullable: self = .nullable
        case .platformType: self = .platform
        }
    }

    var typeNullability: Nullability {
        switch self {
        case .nonNull: .nonNull
        case .nullable: .nullable
        case .platform: .platformType
        }
    }
}

private func resolvePrimitiveUpperBound(
    of root: TypeID,
    arithmetic: Bool,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    var nodes = [root]
    var indices: [TypeID: UInt64] = [root: 0]
    var words: [UInt64] = [0]
    var cursor = 0

    func index(of type: TypeID) -> UInt64 {
        if let existing = indices[type] { return existing }
        let index = UInt64(nodes.count)
        indices[type] = index
        nodes.append(type)
        return index
    }

    func appendChildren(_ children: [TypeID]) {
        words.append(UInt64(children.count))
        for child in children {
            words.append(index(of: child))
        }
    }

    while cursor < nodes.count {
        let type = nodes[cursor]
        cursor += 1
        switch types.kind(of: type) {
        case .any(.nonNull):
            words.append(PrimitiveUpperBoundNodeTag.nonNullAny.rawValue)
        case let .primitive(_, nullability):
            words.append(PrimitiveUpperBoundNodeTag.primitive.rawValue)
            words.append(UInt64(types.makeNonNullable(type).rawValue))
            words.append(UInt64(PrimitiveUpperBoundNullability(nullability).rawValue))
        case let .intersection(parts):
            words.append(PrimitiveUpperBoundNodeTag.intersection.rawValue)
            appendChildren(parts)
        case let .typeParam(parameter):
            let nullability = UInt64(PrimitiveUpperBoundNullability(parameter.nullability).rawValue)
            if let capture = parameter.capture {
                words.append(PrimitiveUpperBoundNodeTag.capture.rawValue)
                words.append(nullability)
                words.append(index(of: capture.upper))
            } else {
                words.append(PrimitiveUpperBoundNodeTag.parameter.rawValue)
                words.append(nullability)
                words.append(UInt64(UInt32(bitPattern: parameter.symbol.rawValue)))
                appendChildren(symbols.typeParameterUpperBounds(for: parameter.symbol))
            }
        default:
            words.append(PrimitiveUpperBoundNodeTag.other.rawValue)
        }
    }
    words[0] = UInt64(nodes.count)

    let result = requireLeanResult(LeanParser.runScan(PrimitiveUpperBoundInput(
        words: words,
        arithmetic: arithmetic
    )))
    if result.status == 1 { return nil }
    guard result.status == 2,
          let identity = Int32(exactly: result.identity),
          case let .primitive(primitive, .nonNull) = types.kind(of: TypeID(rawValue: identity))
    else {
        preconditionFailure("Invalid primitive upper-bound result from Lean.")
    }
    let typeNullability: Nullability = switch result.nullability {
    case .nonNull: .nonNull
    case .nullable: .nullable
    case .platform: .platformType
    }
    return types.make(.primitive(primitive, typeNullability))
}

struct ProjectedReceiverVariancePolicy: Sendable {
    enum Owner: String, CaseIterable {
        case list = "List"
        case set = "Set"
        case collection = "Collection"
        case sequence = "Sequence"
        case map = "Map"
        case mutableMap = "MutableMap"

        init?(memberFQName: [InternedString], knownNames: KnownCompilerNames) {
            guard memberFQName.count == 4, memberFQName[0] == knownNames.kotlin else { return nil }
            switch (memberFQName[1], memberFQName[2]) {
            case (knownNames.collections, knownNames.list): self = .list
            case (knownNames.collections, knownNames.set): self = .set
            case (knownNames.collections, knownNames.collection): self = .collection
            case (knownNames.kotlinSequencesPackage[1], knownNames.sequence): self = .sequence
            case (knownNames.collections, knownNames.map): self = .map
            case (knownNames.collections, knownNames.mutableMap): self = .mutableMap
            default: return nil
            }
        }
    }

    struct Rule: Sendable {
        let signatureMask: UInt8

        func allows(_ candidate: SymbolID, symbols: SymbolTable) -> Bool {
            // Bits represent arities 1 and 2, with the InlineOnly bit second in each pair.
            // Bit 4 covers a missing signature or any other arity.
            if signatureMask == 0b1_1111 { return true }
            guard let arity = symbols.functionSignature(for: candidate)?.parameterTypes.count,
                  arity == 1 || arity == 2
            else {
                return signatureMask & 0b1_0000 != 0
            }
            let inlineOnly = symbols.annotations(for: candidate).contains {
                KnownCompilerAnnotation.inlineOnly.matches($0.annotationFQName)
            }
            let shift = 2 * (arity - 1) + (inlineOnly ? 1 : 0)
            return (signatureMask >> shift) & 1 != 0
        }
    }

    let externalLinks: Set<String>
    let memberRules: [Owner: [StringInternerKey: Rule]]

    init?(serialized: String) {
        // The first row lists link names. Each remaining row contains an owner, a decimal mask, and members.
        let rows = serialized.split(separator: "\n")
        guard let links = rows.first, rows.count == Owner.allCases.count + 1 else { return nil }

        var memberRules: [Owner: [StringInternerKey: Rule]] = [:]
        for row in rows.dropFirst() {
            let fields = row.split(separator: " ")
            guard fields.count >= 3, let owner = Owner(rawValue: String(fields[0])),
                  memberRules[owner] == nil, let mask = UInt8(fields[1]), mask <= 0b1_1111
            else {
                return nil
            }
            var rules: [StringInternerKey: Rule] = [:]
            for name in fields.dropFirst(2) {
                rules[StringInternerKey(String(name))] = Rule(signatureMask: mask)
            }
            memberRules[owner] = rules
        }
        self.externalLinks = Set(links.split(separator: " ").map(String.init))
        self.memberRules = memberRules
    }
}

final class SemaBodyWorker: @unchecked Sendable {
    let driver: TypeCheckDriver

    init(parent: TypeCheckDriver, copyingBindings: Bool = false) {
        let diagnostics = parent.diagnostics.makeWorkerDiagnostics()
        let interner = parent.interner.makeSemaWorkerInterner()
        let types = parent.sema.types.makeSemaWorkerTypes()
        let symbols = parent.sema.symbols.makeSemaWorkerSymbols()
        types.attribution = parent.sema.types.attribution
        symbols.attribution = parent.sema.symbols.attribution
        types.symbolTable = symbols
        let sema = SemaModule(
            symbols: symbols, types: types,
            bindings: copyingBindings ? parent.sema.bindings.makeSemaWorkerBindings() : BindingTable(),
            diagnostics: diagnostics, interner: interner,
            nameBasedDestructuringMode: parent.sema.nameBasedDestructuringMode,
            bundledIndex: parent.sema.bundledIndex
        )
        sema.wellKnownSymbols = parent.sema.wellKnownSymbols
        sema.implicitSignedToUnsignedIntegerConversionEnabled =
            parent.sema.implicitSignedToUnsignedIntegerConversionEnabled
        sema.enumIntrinsicAliasNamesByFile = parent.sema.enumIntrinsicAliasNamesByFile
        let cache = parent.semaCacheContext == nil ? nil : SemaCacheContext()
        let resolver = OverloadResolver()
        resolver.cacheContext = cache
        driver = TypeCheckDriver(
            ast: parent.ast.makeSemaWorkerAST(), sema: sema,
            compilationContext: parent.compilationContext, sourceManager: parent.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: DataFlowAnalyzer(),
            interner: interner, diagnostics: diagnostics, semaCacheContext: cache,
            useNewInference: parent.useNewInference,
            useUnrestrictedBuilderInference: parent.useUnrestrictedBuilderInference,
            useProperTypeInferenceConstraintsProcessing: parent.useProperTypeInferenceConstraintsProcessing,
            globalOptInMarkerNames: parent.globalOptInMarkerNames
        )
    }

    func inferenceContext(file: ASTFile, scope: FileScope) -> TypeInferenceContext {
        let invisibleAccessFiles: Set<Int32> = file.annotations.contains { annotation in
            KnownCompilerAnnotation.suppress.matches(annotation.name) && annotation.arguments.contains {
                let code = $0.filter { $0 != "\"" && $0 != "'" }
                return code == "INVISIBLE_MEMBER" || code == "INVISIBLE_REFERENCE"
            }
        } ? [file.fileID.rawValue] : []
        return TypeInferenceContext(
            ast: driver.ast, sema: driver.sema, resolver: driver.resolver,
            dataFlow: driver.dataFlow, interner: driver.interner, scope: scope,
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [],
            lambdaLabelStack: [], exportBlockLocalsForExpr: nil, flowState: DataFlowState(),
            currentFileID: file.fileID, currentDeclSymbol: nil, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(
                symbols: driver.sema.symbols, sourceManager: driver.sourceManager,
                diagnostics: driver.sema.diagnostics,
                interner: driver.interner,
                invisibleAccessFiles: invisibleAccessFiles
            ),
            outerReceiverTypes: [], semaCacheContext: driver.semaCacheContext,
            useNewInference: driver.useNewInference,
            useUnrestrictedBuilderInference: driver.useUnrestrictedBuilderInference,
            useProperTypeInferenceConstraintsProcessing: driver.useProperTypeInferenceConstraintsProcessing,
            globalOptInMarkerNames: driver.globalOptInMarkerNames
        )
    }
}

extension TypeCheckDriver {
    func notePendingDeclarationDependency(at expression: ExprID) {
        guard !checkingInferredReturnFunctions.isEmpty || !checkingInferredProperties.isEmpty else { return }
        let property = sema.bindings.identifierSymbol(for: expression)
        let callee = sema.bindings.callBinding(for: expression)?.chosenCallee
        let owner = callee.flatMap { sema.symbols.accessorOwnerProperty(for: $0) }
        if property.map({ pendingPropertyTypes.contains($0) }) == true
            || owner.map({ pendingPropertyTypes.contains($0) }) == true
            || callee.map({ deferredInferredReturnFunctions.contains($0) }) == true
        {
            deferredInferredReturnFunctions.formUnion(checkingInferredReturnFunctions)
            deferredInferredProperties.formUnion(checkingInferredProperties)
        }
    }

    func resolveInferredPropertyType(for symbol: SymbolID) {
        guard !checkingInferredReturnFunctions.isEmpty || isCheckingSourceOrderBodies,
              let declaration = inferredPropertyDeclarations[symbol],
              !precheckedPropertyDecls.contains(declaration.declaration)
        else { return }
        guard !checkingInferredProperties.contains(symbol) else {
            diagnostics.error(
                "KSWIFTK-TYPE-0001",
                "Recursive property requires an explicit type.",
                range: declaration.property.range
            )
            return
        }
        declChecker.typeCheckBoundPropertyDecl(
            declaration.property,
            declID: declaration.declaration,
            symbol: symbol,
            ctx: declaration.context,
            initialLocals: declaration.initialLocals,
            solver: solver,
            diagnostics: diagnostics
        )
    }
}

extension TypeCheckDriver {
    func checkDemandedJVMInlineBodies(
        _ pending: inout [SymbolID: (declaration: DeclID, function: FunDecl, context: TypeInferenceContext)]
    ) {
        while !pending.isEmpty {
            let bindings = sema.bindings
            var demanded: Set<SymbolID> = []
            for binding in bindings.callBindings.values where pending[binding.chosenCallee] != nil {
                demanded.insert(binding.chosenCallee)
            }
            for binding in bindings.callableReferenceBindings.values where pending[binding.chosenCallee] != nil {
                demanded.insert(binding.chosenCallee)
            }
            for symbol in bindings.identifierSymbols.values where pending[symbol] != nil {
                demanded.insert(symbol)
            }
            guard !demanded.isEmpty else { return }
            for symbol in demanded.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard let body = pending.removeValue(forKey: symbol),
                      let syntax = compilationContext?.deferredJVMInlineBodies.removeValue(forKey: body.declaration)
                else { continue }
                let expressions = BuildASTPhase(diagnostics: diagnostics).blockExpressions(
                    from: syntax.block, in: syntax.arena, interner: interner, astArena: ast.arena
                )
                let function = body.function.replacingBody(.block(expressions, syntax.arena.node(syntax.block).range))
                ast.arena.replaceDecl(body.declaration, with: .funDecl(function))
                declChecker.typeCheckFunctionDecl(
                    function, symbol: symbol, ctx: body.context,
                    solver: solver, diagnostics: diagnostics
                )
            }
        }
    }
}

extension TypeCheckDriver {
    func validateJVMSequenceSuspensionContexts(inlineLambdaArguments: Set<ExprID>, suspendLambdaArguments: Set<ExprID>) {
        guard sema.requiresResolvedLibraryCalls else { return }
        let knownNames = KnownCompilerNames(interner: interner)
        let scope = sema.symbols.lookup(fqName: knownNames.kotlinSequencesSequenceScopeFQName)
        let builder = knownNames.kotlinSequencesBuilderIteratorFQName
        let builderSuspensions = [interner.intern("yield"), interner.intern("yieldAll")]

        func isScope(_ type: TypeID?, visiting: Set<SymbolID> = []) -> Bool {
            guard let type, let scope else { return false }
            switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
            case let .classType(t): return sema.types.isNominalSubtypeSymbol(t.classSymbol, of: scope)
            case let .typeParam(t):
                guard !visiting.contains(t.symbol) else { return false }
                return sema.symbols.typeParameterUpperBounds(for: t.symbol).contains { isScope($0, visiting: visiting.union([t.symbol])) }
            case let .intersection(parts): return parts.contains { isScope($0, visiting: visiting) }
            default: return false
            }
        }

        func functionType(_ type: TypeID?) -> FunctionType? {
            guard let type, case let .functionType(function) = sema.types.kind(of: type) else { return nil }
            return function
        }

        func receiverWord(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
        }

        for id in callSuspensionContexts.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let context = callSuspensionContexts[id], !suspendingCallNames(for: id).isEmpty else { continue }
            let function = context.function.flatMap { sema.symbols.functionSignature(for: $0) }
            let functionReceiver = function?.receiverType.flatMap { _ in
                context.function.map { SyntheticSymbolScheme.receiverParameterSymbol(for: $0) }
            }
            let ownerName = context.function.flatMap { sema.symbols.symbol($0)?.fqName }
            let stdlibBuilder = sema.isJVMStdlibBuild && ownerName.map {
                $0.count == builder.count + 1 && $0.starts(with: builder) && builderSuspensions.contains($0[builder.count])
            } == true

            var lambdaWords: [UInt64] = []
            lambdaWords.reserveCapacity(context.lambdas.count * 5)
            for lambda in context.lambdas {
                let type = functionType(sema.bindings.exprType(for: lambda))
                let receiver = type?.receiver.map { _ in SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambda) }
                lambdaWords.append(contentsOf: [
                    receiverWord(receiver),
                    isScope(type?.receiver) ? 1 : 0,
                    type?.isSuspend == true ? 1 : 0,
                    suspendLambdaArguments.contains(lambda) ? 1 : 0,
                    inlineLambdaArguments.contains(lambda) ? 1 : 0,
                ])
            }

            let binding = sema.bindings.callBinding(for: id)
            let callee = binding?.chosenCallee
            let signature = callee.flatMap { sema.symbols.functionSignature(for: $0) }
            let parent = callee.flatMap { sema.symbols.parentSymbol(for: $0) }.flatMap { sema.symbols.symbol($0) }
            let callable = functionType(sema.bindings.callableValueCallBinding(for: id)?.functionType)
            let expression = ast.arena.expr(id)
            var hasReceiverArgument = false
            if let callable, case let .call(_, _, arguments, _) = expression {
                hasReceiverArgument = arguments.count == callable.params.count + 1
            }

            let receiverKind: JVMSequenceReceiverKind
            let receiverBinding: SymbolID?
            switch expression {
            case let .memberCall(object, _, _, _, _):
                if case .thisRef = ast.arena.expr(object) {
                    receiverKind = .explicitThis
                    receiverBinding = sema.bindings.identifierSymbol(for: object)
                } else {
                    receiverKind = .other
                    receiverBinding = nil
                }
            case .safeMemberCall:
                receiverKind = .other
                receiverBinding = nil
            default:
                receiverKind = .implicit
                receiverBinding = sema.bindings.implicitExtensionReceiver(for: id)
            }

            let position = UInt64(UInt32(bitPattern: id.rawValue)) + 1
            func optionalReceiverWord(_ symbol: SymbolID?) -> UInt64? {
                symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 }
            }
            guard let result = LeanParser.runScan(JVMSequenceSuspensionInput(
                lambdaWords: lambdaWords,
                position: position,
                functionReceiver: optionalReceiverWord(functionReceiver),
                functionReceiverIsScope: isScope(function?.receiverType),
                functionIsSuspend: function?.isSuspend == true,
                receiverKind: receiverKind,
                receiverBinding: optionalReceiverWord(receiverBinding),
                outerReceiver: optionalReceiverWord(sema.bindings.implicitReceiverOuterReceiver(for: id)),
                dispatchReceiver: optionalReceiverWord(binding?.dispatchReceiverSymbol),
                memberExtension: callee.flatMap { sema.symbols.memberExtensionOwnerSymbol(for: $0) } != nil,
                scopeMember: parent?.fqName == knownNames.kotlinSequencesSequenceScopeFQName,
                scopeExtension: isScope(signature?.receiverType),
                scopeCallable: isScope(callable?.receiver),
                hasReceiverArgument: hasReceiverArgument,
                stdlibBuilder: stdlibBuilder
            )), result.position == nil || result.position == position else {
                diagnostics.error("KSWIFTK-ICE-0001", "Lean JVM sequence suspension validation is unavailable.", range: ast.arena.exprRange(id))
                return
            }
            if let rejectedPosition = result.position {
                let rejected = ExprID(rawValue: Int32(bitPattern: UInt32(rejectedPosition - 1)))
                diagnostics.error("KSWIFTK-SEMA-0310", "Restricted SequenceScope suspension may only call suspending members or extensions on the same receiver.", range: ast.arena.exprRange(rejected))
            }
        }
    }
}

private typealias JVMSequenceReceiverKind = LeanBindings.Runtime.JVMSequenceSuspension.ReceiverKind

extension TypeCheckDriver {
    func suspendingCallNames(for id: ExprID) -> [String] {
        var callees: [SymbolID] = []
        if let call = sema.bindings.callBinding(for: id) { callees.append(call.chosenCallee) }
        if let call = sema.bindings.indexedCompoundAssignElementOperatorBindings[id]?.call { callees.append(call.chosenCallee) }
        if let call = sema.bindings.indexedCompoundAssignOperatorBindings[id]?.setCall { callees.append(call.chosenCallee) }
        if let loop = sema.bindings.loopIterationBindings[id] {
            if let call = loop.iteratorCall { callees.append(call.chosenCallee) }
            callees.append(loop.hasNextCall.chosenCallee)
            callees.append(loop.nextCall.chosenCallee)
        }
        if let components = sema.bindings.destructuringComponentCallees[id] {
            for index in components.keys.sorted() {
                if let callee = components[index] { callees.append(callee) }
            }
        }
        var seen: Set<SymbolID> = []
        var names = callees.compactMap { callee -> String? in
            guard seen.insert(callee).inserted,
                  sema.symbols.functionSignature(for: callee)?.isSuspend == true,
                  let symbol = sema.symbols.symbol(callee) else { return nil }
            return interner.resolve(symbol.name)
        }
        if let binding = sema.bindings.callableValueCallBinding(for: id),
           case let .functionType(function) = sema.types.kind(of: binding.functionType),
           function.isSuspend {
            names.append("invoke")
        }
        if let specialName = specialSuspendingCallNames[id] {
            names.append(specialName)
        }
        return names
    }

    func validateSuspensionContexts(
        inlineLambdaArguments: Set<ExprID>,
        suspendLambdaArguments: Set<ExprID>
    ) {
        validateJVMSequenceSuspensionContexts(inlineLambdaArguments: inlineLambdaArguments, suspendLambdaArguments: suspendLambdaArguments)
        func functionType(_ exprID: ExprID) -> FunctionType? {
            guard let type = sema.bindings.samUnderlyingFunctionType(for: exprID) ?? sema.bindings.exprTypes[exprID] else { return nil }
            if case let .functionType(function) = sema.types.kind(of: sema.types.makeNonNullable(type)) {
                return function
            }
            return sema.types.nominalFunctionType(for: type)
        }

        func allowsSuspension(in context: SuspensionContext) -> Bool {
            let functionIsSuspend = context.function.flatMap { sema.symbols.functionSignature(for: $0) }?.isSuspend == true
            let lambdaFlags = context.lambdas.map { lambda in
                LeanParser.suspensionContextLambdaFlags(
                    suppliesSuspension: functionType(lambda)?.isSuspend == true || suspendLambdaArguments.contains(lambda),
                    inheritsInline: inlineLambdaArguments.contains(lambda)
                )
            }
            return requireLeanResult(LeanParser.suspensionContextAllowsSuspension(
                functionIsSuspend: functionIsSuspend,
                lambdaFlags: lambdaFlags
            ))
        }

        for id in callSuspensionContexts.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let context = callSuspensionContexts[id] else { continue }
            if !allowsSuspension(in: context) {
                for name in suspendingCallNames(for: id) {
                    diagnostics.error(
                        "KSWIFTK-SEMA-0308",
                        "Suspend function '\(name)' can only be called from a coroutine or another suspend function.",
                        range: ast.arena.exprRange(id)
                    )
                }
            }
        }

        for id in coroutineContextPropertySuspensionContexts.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let context = coroutineContextPropertySuspensionContexts[id], !allowsSuspension(in: context) else { continue }
            diagnostics.error(
                "KSWIFTK-SEMA-0313",
                "Suspend property 'val coroutineContext: CoroutineContext' can only be accessed from a coroutine or suspend function.",
                range: ast.arena.exprRange(id)
            )
        }
    }
}

extension TypeCheckSemaPhase {
    func validateWorkerExecuteJobs(ast: ASTModule, sema: SemaModule, ctx: CompilationContext) {
        let fqName = ["kotlin", "native", "concurrent", "execute"].map(ctx.interner.intern)
        for (exprID, binding) in sema.bindings.callBindings.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName == fqName,
                  sema.symbols.isSourceBackedSymbol(binding.chosenCallee)
            else { continue }
            if let file = symbol.declSite?.start.file,
               ctx.sourceManager.origin(of: file) != .bundledStdlib {
                continue
            }
            guard let receiver = sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType,
                  case let .classType(worker) = sema.types.kind(of: sema.types.makeNonNullable(receiver)),
                  sema.symbols.symbol(worker.classSymbol)?.fqName
                    == Array(fqName.dropLast()) + [ctx.interner.intern("Worker")]
            else { continue }
            sema.bindings.markWorkerExecuteCallee(binding.chosenCallee)
            let args: [CallArgument]
            switch ast.arena.expr(exprID) {
            case let .call(_, _, arguments, _),
                 let .memberCall(_, _, _, arguments, _),
                 let .safeMemberCall(_, _, _, arguments, _):
                args = arguments
            default:
                continue
            }
            guard let jobIndex = args.indices.first(where: { (binding.parameterMapping[$0] ?? $0) == 2 })
            else { continue }
            let job = args[jobIndex].expr
            if let range = ast.arena.exprRange(job) {
                sema.bindings.bindWorkerExecuteJobRange(job, range: range)
            }
            let isStaticCallable: Bool
            switch ast.arena.expr(job) {
            case .lambdaLiteral:
                isStaticCallable = sema.bindings.captureSymbols(for: job).allSatisfy {
                    sema.symbols.symbol($0)?.kind == .function
                }
            case let .callableRef(receiver, _, _):
                isStaticCallable = sema.bindings.captureSymbols(for: job).isEmpty
                    && sema.bindings.implicitReceiverMemberNames[job] == nil
                    && (receiver == nil || sema.bindings.isUnboundCallableRef(job))
            default:
                isStaticCallable = false
            }
            if !isStaticCallable {
                ctx.diagnostics.error(
                    "KSWIFTK-SEMA-0430",
                    "Worker.execute job must be a non-capturing lambda or an unbound callable reference.",
                    range: ast.arena.exprRange(job)
                )
            }
        }
    }
}
