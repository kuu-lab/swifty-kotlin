import Foundation

// MARK: - AccessorBackingField

extension LeanParser {
    private typealias InspectAccessorExpr = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt8
    private typealias BindAccessorExpr = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt8
    private typealias ReadAccessorChild = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int) -> UInt64
    private typealias ScanAccessor = @convention(c) (
        UnsafeMutableRawPointer, InspectAccessorExpr, BindAccessorExpr, ReadAccessorChild
    ) -> UInt64

    private static let scanAccessorEntry = featureSymbol(
        "kswiftk_lean_parser_scan_accessor_backing_field", as: ScanAccessor.self
    )

    private final class AccessorScan {
        // Shape and slot codes mirror ParserProofs.Runtime.AccessorBackingField.
        enum Shape: UInt8 {
            case leaf, read, write, compoundWrite, unary, binary, ternary
            case sequence, leadingSequence, leadingSequenceTrailing, sequenceTrailing
            case whenExpr, localFunction, lambda, nominalDeclaration, objectLiteral, doWhile
        }

        enum Slot: UInt8 {
            case root, first, second, third, sequence, branchCondition, branchGuard, branchBody
        }

        struct Node {
            let shape: Shape
            var name: InternedString?
            var first: ExprID?
            var second: ExprID?
            var third: ExprID?
            var sequence: [ExprID] = []
            var branches: [WhenBranch] = []
        }

        let arena: ASTArena
        let fieldName: InternedString
        let roots: [ExprID]
        let binds: (ExprID) -> Bool
        var current = Node(shape: .leaf)

        init(arena: ASTArena, fieldName: InternedString, roots: [ExprID], binds: @escaping (ExprID) -> Bool) {
            self.arena = arena
            self.fieldName = fieldName
            self.roots = roots
            self.binds = binds
        }

        static func expressions(in body: FunctionBody) -> [ExprID] {
            switch body {
            case .unit: []
            case .expr(let id, _): [id]
            case .block(let ids, _): ids
            }
        }

        func project(_ id: ExprID) -> Node {
            guard let expr = arena.expr(id) else { return Node(shape: .leaf) }
            switch expr {
            case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
                 .floatLiteral, .doubleLiteral, .charLiteral, .nullLiteral,
                 .boolLiteral, .stringLiteral, .breakExpr, .continueExpr, .superRef, .thisRef:
                return Node(shape: .leaf)
            case .nameRef(let name, _):
                return Node(shape: .read, name: name)
            case .localAssign(let name, let value, _):
                return Node(shape: .write, name: name, first: value)
            case .compoundAssign(_, let name, let value, _):
                return Node(shape: .compoundWrite, name: name, first: value)
            case .localNominalDecl:
                return Node(shape: .nominalDeclaration)
            case .objectLiteral:
                return Node(shape: .objectLiteral)
            case .stringTemplate(let parts, _):
                return Node(shape: .sequence, sequence: parts.compactMap { part in
                    if case .expression(let id) = part { return id }
                    return nil
                })
            case .forExpr(_, let iterable, let body, _, _),
                 .forDestructuringExpr(_, let iterable, let body, _, _):
                return Node(shape: .binary, first: iterable, second: body)
            case .whileExpr(let condition, let body, _, _):
                return Node(shape: .binary, first: condition, second: body)
            case .doWhileExpr(let body, let condition, _, _):
                return Node(shape: .doWhile, first: condition, second: body)
            case .localDecl(_, _, _, let initializer, _, _, _),
                 .returnExpr(let initializer, _, _), .callableRef(let initializer, _, _):
                return Node(shape: .unary, first: initializer)
            case .throwExpr(let value, _), .destructuringDecl(_, _, let value, _),
                 .unaryExpr(_, let value, _), .isCheck(let value, _, _, _),
                 .asCast(let value, _, _, _), .nullAssert(let value, _):
                return Node(shape: .unary, first: value)
            case .memberAssign(let receiver, _, let value, _),
                 .safeMemberAssign(let receiver, _, let value, _),
                 .memberCompoundAssign(_, let receiver, _, let value, _):
                return Node(shape: .binary, first: receiver, second: value)
            case .indexedAssign(let receiver, let indices, let value, _),
                 .indexedCompoundAssign(_, let receiver, let indices, let value, _):
                return Node(shape: .leadingSequenceTrailing, first: receiver, third: value, sequence: indices)
            case .call(let callee, _, let args, _),
                 .memberCall(let callee, _, _, let args, _),
                 .safeMemberCall(let callee, _, _, let args, _):
                return Node(shape: .leadingSequence, first: callee, sequence: args.map(\.expr))
            case .indexedAccess(let receiver, let indices, _):
                return Node(shape: .leadingSequence, first: receiver, sequence: indices)
            case .binary(_, let lhs, let rhs, _),
                 .inExpr(let lhs, let rhs, _), .notInExpr(let lhs, let rhs, _):
                return Node(shape: .binary, first: lhs, second: rhs)
            case .whenExpr(let subject, let branches, let elseExpr, _):
                return Node(shape: .whenExpr, first: subject, third: elseExpr, branches: branches)
            case .ifExpr(let condition, let thenExpr, let elseExpr, _):
                return Node(shape: .ternary, first: condition, second: thenExpr, third: elseExpr)
            case .tryExpr(let body, let catchClauses, let finallyExpr, _):
                return Node(shape: .leadingSequenceTrailing, first: body, third: finallyExpr, sequence: catchClauses.map(\.body))
            case .lambdaLiteral(_, let body, _, _):
                return Node(shape: .lambda, first: body)
            case .localFunDecl(_, _, _, _, let body, _, _, _, _):
                return Node(shape: .localFunction, sequence: Self.expressions(in: body))
            case .blockExpr(let statements, let trailingExpr, _):
                return Node(shape: .sequenceTrailing, third: trailingExpr, sequence: statements)
            }
        }

        func child(in slot: Slot, branch: Int, index: Int) -> ExprID? {
            switch slot {
            case .root: roots.indices.contains(index) ? roots[index] : nil
            case .first: current.first
            case .second: current.second
            case .third: current.third
            case .sequence: current.sequence.indices.contains(index) ? current.sequence[index] : nil
            case .branchCondition:
                if current.branches.indices.contains(branch),
                   current.branches[branch].conditions.indices.contains(index) {
                    current.branches[branch].conditions[index]
                } else {
                    nil
                }
            case .branchGuard: current.branches.indices.contains(branch) ? current.branches[branch].guard_ : nil
            case .branchBody: current.branches.indices.contains(branch) ? current.branches[branch].body : nil
            }
        }
    }

    private static let inspectAccessorExpr: InspectAccessorExpr = { pointer, rawID in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        let node = scan.project(ExprID(rawValue: Int32(bitPattern: rawID)))
        scan.current = node
        return node.shape.rawValue | (node.name == scan.fieldName ? 0x80 : 0)
    }

    private static let bindAccessorExpr: BindAccessorExpr = { pointer, rawID in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        return scan.binds(ExprID(rawValue: Int32(bitPattern: rawID))) ? 1 : 0
    }

    private static let readAccessorChild: ReadAccessorChild = { pointer, code, branch, index in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        guard let slot = AccessorScan.Slot(rawValue: code),
              let id = scan.child(in: slot, branch: branch, index: index)
        else { return .max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    static func accessorUsesBackingField(
        _ accessor: PropertyAccessorDecl,
        arena: ASTArena,
        fieldName: InternedString,
        diagnostics: DiagnosticEngine?,
        isBackingFieldReference: (ExprID) -> Bool
    ) -> Bool {
        let roots = AccessorScan.expressions(in: accessor.body)
        guard !roots.isEmpty else { return false }
        guard let scanAccessorEntry else {
            reportUnavailable(diagnostics, at: accessor.range)
            return false
        }
        let result = withoutActuallyEscaping(isBackingFieldReference) { binds in
            let scan = AccessorScan(arena: arena, fieldName: fieldName, roots: roots, binds: binds)
            return withExtendedLifetime(scan) {
                scanAccessorEntry(
                    Unmanaged.passUnretained(scan).toOpaque(), inspectAccessorExpr, bindAccessorExpr, readAccessorChild
                )
            }
        }
        if result == UInt64.max {
            reportUnavailable(diagnostics, at: accessor.range)
        }
        return result == 1
    }
}

// MARK: - SetterParameter

extension LeanParser {
    private enum SetterParameterToken: UInt64 {
        case other = 0
        case openParen = 1
        case closeParen = 2
        case openBracket = 3
        case closeBracket = 4
        case colon = 5
        case name = 6

        init(_ kind: TokenKind) {
            switch kind {
            case .symbol(.lParen): self = .openParen
            case .symbol(.rParen): self = .closeParen
            case .symbol(.lBracket): self = .openBracket
            case .symbol(.rBracket): self = .closeBracket
            case .symbol(.colon): self = .colon
            default:
                self = kind.isLabelName && TypeRefParserCore.isDeclarationNameToken(kind) ? .name : .other
            }
        }
    }

    static func setterParameterScan(_ tokens: [Token]) -> SetterParameterResult? {
        let input = SetterParameterInput(tokens: tokens.map { SetterParameterToken($0.kind).rawValue })
        guard let result = runScan(input),
              result.name <= UInt64(tokens.count),
              result.missingType <= UInt64(tokens.count),
              result.modifierPrefix.allSatisfy({ $0 > 0 && $0 <= UInt64(tokens.count) })
        else {
            return nil
        }
        return result
    }
}

// MARK: - PropertyFieldTarget

extension LeanParser {
    enum PropertyFieldTargetPlan: UInt8 {
        case reject = 0
        case allow = 1
        case inspectAccessors = 2
    }

    private static let propertyFieldTargetBinding = PropertyFieldTargetScalar(resolve: resolveFeatureSymbol)

    static func propertyFieldTargetPlan(
        _ input: PropertyFieldTargetInput,
        diagnostics: DiagnosticEngine,
        at range: SourceRange
    ) -> PropertyFieldTargetPlan? {
        guard let tag = propertyFieldTargetBinding?.call(input)?.plan,
              let plan = PropertyFieldTargetPlan(rawValue: tag)
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return plan
    }
}

// MARK: - PropertyInitialization

extension LeanParser {
    typealias PropertyInitializationDiagnostic = LeanBindings.PropertyInitialization.Diagnostic

    private static let propertyInitializationBinding =
        PropertyInitializationScalar(resolve: resolveFeatureSymbol)

    static func propertyInitializationDiagnostic(
        _ input: PropertyInitializationInput,
        usesBackingField: @autoclosure () -> Bool
    ) -> PropertyInitializationDiagnostic {
        guard let plan = propertyInitializationBinding?.call(input) else {
            preconditionFailure("Lean property initialization plan is unavailable")
        }
        return plan.scansBackingField && usesBackingField()
            ? plan.withBackingField
            : plan.withoutBackingField
    }
}

// MARK: - PropertyStubCreatePlan

extension LeanParser {
    private static let propertyStubCreatePlanScalar: PropertyStubCreatePlanScalar? = {
        PropertyStubCreatePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyStubCreatePlan(
        isLocal: Bool,
        ownerKind: UInt8,
        hasExtensionReceiver: Bool,
        isMutable: Bool,
        wrapperAvailable: Bool,
        hasDelegateValue: Bool
    ) -> PropertyStubCreatePlanResult? {
        propertyStubCreatePlanScalar?.call(
            PropertyStubCreatePlanInput(
                isLocal: isLocal,
                ownerKind: ownerKind,
                hasExtensionReceiver: hasExtensionReceiver,
                isMutable: isMutable,
                wrapperAvailable: wrapperAvailable,
                hasDelegateValue: hasDelegateValue
            )
        )
    }
}

// MARK: - InferredPropertyPrecheck

extension LeanParser {
    typealias InferredPropertyProbe = LeanBindings.InferredPropertyPrecheck.Probe

    private static let inferredPropertyPrecheckBinding =
        InferredPropertyPrecheckScalar(resolve: resolveFeatureSymbol)

    static func inferredPropertyProbe(
        _ property: PropertyDecl,
        hasResolvedReceiver: Bool,
        isLazyDelegate: Bool
    ) -> InferredPropertyProbe {
        let getter: LeanBindings.InferredPropertyPrecheck.GetterShape = switch property.getter {
        case nil: .absent
        case let getter? where getter.body.isExpressionBody: .expression
        default: .other
        }
        let setter: LeanBindings.InferredPropertyPrecheck.SetterShape = switch property.setter?.body {
        case nil: .absent
        case .unit: .unit
        default: .body
        }
        let input = InferredPropertyPrecheckInput(
            hasDeclaredType: property.type != nil,
            hasBackingField: property.explicitBackingField != nil,
            hasReceiver: property.receiverType != nil,
            hasResolvedReceiver: hasResolvedReceiver,
            isVar: property.isVar,
            hasTypeParameters: !property.typeParams.isEmpty,
            hasContextReceivers: !property.contextReceivers.isEmpty,
            getter: getter,
            getterHasReturnType: property.getter?.returnType != nil,
            setter: setter,
            hasInitializer: property.initializer != nil,
            hasDelegate: property.delegateExpression != nil,
            isLazyDelegate: isLazyDelegate,
            hasDelegateParameters: !property.delegateBodyParams.isEmpty,
            hasDelegateExpressionBody: property.delegateBody?.isExpressionBody == true
        )
        return requireLeanResult(inferredPropertyPrecheckBinding?.call(input)).probe
    }
}

// MARK: - InferredPropertyPublication

extension LeanParser {
    typealias InferredPropertyPublication = LeanBindings.InferredPropertyPublication.Publication

    private static let inferredPropertyPublicationBinding = InferredPropertyPublicationScalar(
        resolve: resolveFeatureSymbol
    )

    static func inferredPropertyPublication(_ property: PropertyDecl) -> InferredPropertyPublication {
        let getterBody: LeanBindings.InferredPropertyPublication.AccessorBody = switch property.getter?.body {
        case .unit, nil: .absentOrUnit
        case .block: .block
        case .expr: .expression
        }
        let result = requireLeanResult(inferredPropertyPublicationBinding?.call(
            InferredPropertyPublicationInput(
                hasDeclaredType: property.type != nil,
                hasBackingField: property.explicitBackingField != nil,
                hasReceiver: property.receiverType != nil,
                hasDelegate: property.delegateExpression != nil,
                hasInitializer: property.initializer != nil,
                isVar: property.isVar,
                hasContextReceivers: !property.contextReceivers.isEmpty,
                hasTypeParameters: !property.typeParams.isEmpty,
                getterHasReturnType: property.getter?.returnType != nil,
                getterBody: getterBody,
                hasSetter: property.setter != nil,
                setterHasBody: property.setter.map { $0.body != .unit } == true
            )
        ))
        return result.publication
    }
}

// MARK: - MemberPropertyRecheck

extension LeanParser {
    private static let memberPropertyRecheckBinding = MemberPropertyRecheckScalar(resolve: resolveFeatureSymbol)

    static func needsMemberPropertyRecheck(
        _ property: PropertyDecl,
        hasNestedClasses: Bool,
        diagnostics: DiagnosticEngine
    ) -> Bool {
        let input = MemberPropertyRecheckInput(
            hasGetter: property.getter == nil ? 0 : 1,
            hasInitializer: property.initializer == nil ? 0 : 1,
            hasDelegate: property.delegateExpression == nil ? 0 : 1,
            hasBackingField: property.explicitBackingField == nil ? 0 : 1,
            hasNestedClasses: hasNestedClasses ? 1 : 0
        )
        guard let result = memberPropertyRecheckBinding?.call(input) else {
            reportUnavailable(diagnostics, at: property.range)
            return false
        }
        return result.recheck == 1
    }
}

// MARK: - MemberWriteApproximation

enum LeanMemberWriteApproximation {
    enum Bound: UInt8 {
        case lower = 0
        case upper = 1

        var functionInput: Bound {
            Bound(rawValue: decision(.functionInput, bound: self))!
        }
    }

    enum ArgumentPlan: UInt8 {
        case lower = 0
        case upper = 1
        case compareBounds = 2
        case keep = 3
    }

    enum InvariantResult: UInt8 {
        case exact = 0
        case out = 1
        case `in` = 2
        case nothing = 3
        case nullableAny = 4
    }

    enum CycleResult: UInt8 {
        case nothing = 0
        case nullableAny = 1
    }

    enum BoundSource: UInt8 {
        case argument = 0
        case declared = 1
        case nothing = 2
    }

    private enum Operation: UInt8 {
        case receiverBounds = 0
        case functionInput = 1
        case argument = 2
        case invariant = 3
        case cycle = 4
    }

    private enum BoundRelation: UInt8 {
        case equal = 0
        case lowerIsBottom = 1
        case different = 2
    }

    private static let binding = MemberWriteApproximationScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func receiverBounds(for argument: TypeArg) -> (BoundSource, BoundSource) {
        let sources = decision(.receiverBounds, first: projectionTag(of: argument))
        return (BoundSource(rawValue: sources & 3)!, BoundSource(rawValue: sources >> 2)!)
    }

    static func argumentPlan(
        _ argument: TypeArg, declaration: TypeVariance, bound: Bound
    ) -> ArgumentPlan {
        let tag: UInt8
        switch declaration {
        case .invariant: tag = 0
        case .out: tag = 1
        case .in: tag = 2
        }
        return ArgumentPlan(rawValue: decision(
            .argument, bound: bound, first: projectionTag(of: argument), second: tag
        ))!
    }

    static func resolveInvariant(
        bound: Bound, low: TypeID, high: TypeID, canProject: Bool, types: TypeSystem
    ) -> InvariantResult {
        let relation: BoundRelation
        if low == high {
            relation = .equal
        } else if low == types.nothingType || low == types.nullableNothingType {
            relation = .lowerIsBottom
        } else {
            relation = .different
        }
        return InvariantResult(rawValue: decision(
            .invariant, bound: bound, first: relation.rawValue, second: canProject ? 1 : 0
        ))!
    }

    static func resolveCycle(bound: Bound) -> CycleResult {
        CycleResult(rawValue: decision(.cycle, bound: bound))!
    }

    private static func projectionTag(of argument: TypeArg) -> UInt8 {
        switch argument {
        case .invariant: 0
        case .out: 1
        case .in: 2
        case .star: 3
        }
    }

    private static func decision(
        _ operation: Operation, bound: Bound = .lower, first: UInt8 = 0, second: UInt8 = 0
    ) -> UInt8 {
        guard let result = binding?.call(MemberWriteApproximationInput(
            operation: operation.rawValue, bound: bound.rawValue, first: first, second: second
        )) else {
            preconditionFailure("Missing Lean member write approximation")
        }
        return result.action
    }
}

// MARK: - ConstPropertyValidation

extension LeanParser {
    private static let constPropertyHeaderBinding = ConstPropertyHeaderScalar(resolve: resolveFeatureSymbol)
    private static let constPropertyPositionBinding = ConstPropertyPositionScalar(resolve: resolveFeatureSymbol)

    static func constPropertyHeader(
        isVar: Bool,
        hasGetter: Bool,
        hasInitializer: Bool,
        annotatedType: TypeKind?
    ) -> ConstPropertyHeaderResult {
        let annotation: LeanBindings.ConstPropertyValidation.AnnotationKind
        let isNonNull: Bool
        switch annotatedType {
        case .none:
            (annotation, isNonNull) = (.inferred, false)
        case .some(.primitive(_, let nullability)):
            (annotation, isNonNull) = (.primitive, nullability == .nonNull)
        case .some(.stringStruct(let nullability)):
            (annotation, isNonNull) = (.string, nullability == .nonNull)
        default:
            (annotation, isNonNull) = (.other, false)
        }

        guard let result = constPropertyHeaderBinding?.call(ConstPropertyHeaderInput(
            isVar: isVar,
            hasGetter: hasGetter,
            hasInitializer: hasInitializer,
            annotation: annotation,
            isNonNull: isNonNull
        )) else {
            preconditionFailure("Lean const property header validation is unavailable")
        }
        return result
    }

    static func constPropertyPosition(
        site: DeclarationPositionValidator.OwnerSite,
        isVar: Bool
    ) -> ConstPropertyPositionResult {
        let owner: LeanBindings.ConstPropertyValidation.OwnerSite = switch site {
        case .file: .file
        case .function: .function
        case .nominal(let nominal):
            switch nominal.kind {
            case .object: .object
            case .companionObject: .companion
            default: .otherNominal
            }
        }

        guard let result = constPropertyPositionBinding?.call(ConstPropertyPositionInput(
            site: owner,
            isVar: isVar
        )) else {
            preconditionFailure("Lean const property position validation is unavailable")
        }
        return result
    }
}

// MARK: - DelegateConstraintRefinement

extension LeanParser {
    static func delegateConstraintRefinement(
        edges: [(subtype: TypeVarID, supertype: TypeVarID)],
        concreteTypes: [TypeID?],
        round: Int
    ) -> [VariableConstraint]? {
        // Variable IDs in this inference context are dense offsets into the solver snapshot.
        var words: [UInt64] = concreteTypes.map { $0 == nil ? 0 : 1 }
        for edge in edges {
            words.append(UInt64(edge.subtype.rawValue))
            words.append(UInt64(edge.supertype.rawValue))
        }
        guard let plan = runScan(DelegateConstraintRefinementInput(
            words: words,
            variableCount: UInt64(concreteTypes.count),
            round: UInt64(round)
        )) else { return nil }

        var constraints: [VariableConstraint] = []
        constraints.reserveCapacity(plan.actions.count)
        // The low bit denotes an upper bound and the other bits identify the edge.
        for action in plan.actions {
            let edgeIndex = action / 2
            guard edgeIndex < UInt64(edges.count) else { return nil }
            let edge = edges[Int(edgeIndex)]
            if action.isMultiple(of: 2) {
                guard let lower = concreteTypes[Int(edge.subtype.rawValue)] else { return nil }
                constraints.append(VariableConstraint(kind: .subtype, left: .type(lower), right: .variable(edge.supertype)))
            } else {
                guard let upper = concreteTypes[Int(edge.supertype.rawValue)] else { return nil }
                constraints.append(VariableConstraint(kind: .subtype, left: .variable(edge.subtype), right: .type(upper)))
            }
        }
        return constraints
    }
}

// MARK: - DelegateFactoryCandidateTiers

extension LeanParser {
    static func delegateFactoryCandidateTiers(
        hasExplicitReceiver: Bool,
        local: [SymbolID],
        receiver: [SymbolID],
        implicitReceivers: [[SymbolID]],
        scope: [SymbolID],
        constructors: [SymbolID]
    ) -> [[SymbolID]]? {
        var words: [UInt64] = []
        for tier in [local, receiver, scope, constructors] + implicitReceivers {
            words.append(UInt64(tier.count))
            words.append(contentsOf: tier.map { UInt64(UInt32(bitPattern: $0.rawValue)) })
        }
        guard let result = runScan(DelegateFactoryCandidateTiersInput(
            words: words,
            hasExplicitReceiver: hasExplicitReceiver
        )), result.valid else {
            return nil
        }
        var tiers: [[SymbolID]] = []
        var offset = 0
        while offset < result.tiers.count {
            let remaining = result.tiers.count - offset - 1
            let count = result.tiers[offset]
            guard count > 0, count <= UInt64(remaining) else { return nil }
            let start = offset + 1
            let end = start + Int(count)
            var tier: [SymbolID] = []
            tier.reserveCapacity(Int(count))
            for word in result.tiers[start ..< end] {
                guard let bits = UInt32(exactly: word) else { return nil }
                tier.append(SymbolID(rawValue: Int32(bitPattern: bits)))
            }
            tiers.append(tier)
            offset = end
        }
        return tiers
    }
}

// MARK: - DelegateHandleStoragePlan

enum DelegateHandleOwnerKind: UInt64 {
    case topLevel = 0
    case classOwner = 1
    case interfaceOwner = 2
    case objectOwner = 3
    case enumClassOwner = 4
    case other = 5

    init(symbolKind: SymbolKind?) {
        guard let symbolKind else {
            self = .topLevel
            return
        }
        switch symbolKind {
        case .class:
            self = .classOwner
        case .interface:
            self = .interfaceOwner
        case .object:
            self = .objectOwner
        case .enumClass:
            self = .enumClassOwner
        default:
            self = .other
        }
    }
}

enum DelegateHandleStoragePlan: UInt64 {
    case global = 0
    case dispatchReceiverField = 1
    case implicitReceiverField = 2
    case enumPropertyHelper = 3

    static func fallback(
        ownerKind: DelegateHandleOwnerKind,
        isObjectLiteralProperty: Bool,
        hasFieldOffset: Bool,
        hasDispatchReceiver: Bool,
        hasImplicitReceiver: Bool,
        hasEnumStorageName: Bool
    ) -> Self {
        if ownerKind == .enumClassOwner, hasImplicitReceiver, hasEnumStorageName {
            return .enumPropertyHelper
        }
        let ownerStoresInInstanceField = switch ownerKind {
        case .classOwner, .interfaceOwner:
            true
        case .objectOwner:
            isObjectLiteralProperty
        default:
            false
        }
        if hasFieldOffset, ownerStoresInInstanceField {
            if hasDispatchReceiver { return .dispatchReceiverField }
            if hasImplicitReceiver { return .implicitReceiverField }
        }
        return .global
    }
}

extension LeanParser {
    static func delegateHandleStoragePlans(
        _ inputs: [DelegateHandleStoragePlanInput]
    ) -> [DelegateHandleStoragePlan]? {
        guard let results = runWordBatch(inputs), results.count == inputs.count else { return nil }
        let plans = results.compactMap { DelegateHandleStoragePlan(rawValue: $0.plan) }
        return plans.count == results.count ? plans : nil
    }

    static func delegateHandleStoragePlan(
        ownerKind: DelegateHandleOwnerKind,
        isObjectLiteralProperty: Bool,
        hasFieldOffset: Bool,
        hasDispatchReceiver: Bool,
        hasImplicitReceiver: Bool,
        hasEnumStorageName: Bool
    ) -> DelegateHandleStoragePlan? {
        let input = DelegateHandleStoragePlanInput(
            ownerKind: ownerKind.rawValue,
            isObjectLiteralProperty: isObjectLiteralProperty,
            hasFieldOffset: hasFieldOffset,
            hasDispatchReceiver: hasDispatchReceiver,
            hasImplicitReceiver: hasImplicitReceiver,
            hasEnumStorageName: hasEnumStorageName
        )
        return delegateHandleStoragePlans([input])?.first
    }
}

// MARK: - DelegateMemberDispatch

struct DelegateMemberDispatchPlan {
    enum Resolution: UInt8, CaseIterable {
        case direct
        case pending
        case virtual
    }

    enum Route: UInt8 {
        case direct
        case knownInterfaceSlot
        case resolveVirtual
        case resolvedVirtual
    }

    enum ArgumentGroup: UInt64 {
        case captures
        case dispatchReceiver
        case delegateReceiver
        case extraArguments
    }

    let route: Route
    let usesDispatchReceiver: Bool
    let argumentGroups: [ArgumentGroup]
}

extension LeanParser {
    static func delegateMemberDispatchPlan(
        knownInterfaceSlot: Bool,
        hasDispatchReceiver: Bool,
        resolution: DelegateMemberDispatchPlan.Resolution
    ) -> DelegateMemberDispatchPlan {
        let input = DelegateMemberDispatchInput(
            knownInterfaceSlot: knownInterfaceSlot,
            hasDispatchReceiver: hasDispatchReceiver,
            resolution: resolution.rawValue
        )
        let result = requireLeanResult(runScan(input))
        return DelegateMemberDispatchPlan(
            route: requireLeanResult(DelegateMemberDispatchPlan.Route(rawValue: result.route)),
            usesDispatchReceiver: result.usesDispatchReceiver,
            argumentGroups: result.argumentGroups.map {
                requireLeanResult(DelegateMemberDispatchPlan.ArgumentGroup(rawValue: $0))
            }
        )
    }
}

// MARK: - DelegateReceiverProjection

extension LeanParser {
    enum DelegateReceiverKind: UInt8, CaseIterable {
        case other = 0
        case nominal = 1
        case typeParameter = 2
        case capturedParameter = 3

        init(_ kind: TypeKind) {
            switch kind {
            case .classType: self = .nominal
            case let .typeParam(parameter):
                self = parameter.capture == nil ? .typeParameter : .capturedParameter
            default: self = .other
            }
        }
    }

    enum DelegateReceiverPlan: UInt8 {
        case reject = 0
        case projectNominal = 1
        case checkUpperBounds = 2
        case checkSubtype = 3
    }

    private static let delegateReceiverProjectionBinding = DelegateReceiverProjectionScalar(
        resolve: resolveFeatureSymbol
    )

    static func delegateReceiverProjectionPlan(
        actualIsNominal: Bool,
        declaredKind: DelegateReceiverKind,
        actualNullability: Nullability,
        declaredNullability: Nullability
    ) -> DelegateReceiverPlan {
        func nullabilityTag(_ nullability: Nullability) -> UInt8 {
            switch nullability {
            case .nonNull: 0
            case .nullable: 1
            case .platformType: 2
            }
        }

        let input = DelegateReceiverProjectionInput(
            actualIsNominal: actualIsNominal ? 1 : 0,
            declaredKind: declaredKind.rawValue,
            actualNullability: nullabilityTag(actualNullability),
            declaredNullability: nullabilityTag(declaredNullability)
        )
        return requireLeanResult(
            delegateReceiverProjectionBinding?.call(input).flatMap { DelegateReceiverPlan(rawValue: $0.tag) }
        )
    }
}

// MARK: - PropertyReferenceGetterRoute

extension LeanParser {
    private static let propertyReferenceGetterRouteScalar: PropertyReferenceGetterRouteScalar? = {
        PropertyReferenceGetterRouteScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceGetterRoute(
        cachedVirtualThunk: UInt8,
        virtualGetterAvailable: UInt8,
        sourceGetterAvailable: UInt8,
        externalGetterAvailable: UInt8
    ) -> UInt8? {
        propertyReferenceGetterRouteScalar?.call(
            PropertyReferenceGetterRouteInput(
                cachedVirtualThunk: cachedVirtualThunk,
                virtualGetterAvailable: virtualGetterAvailable,
                sourceGetterAvailable: sourceGetterAvailable,
                externalGetterAvailable: externalGetterAvailable
            )
        )?.tag
    }
}

// MARK: - PropertyReferenceInterfaceRegistration

extension LeanParser {
    private static let propertyReferenceInterfaceRegistrationScalar: PropertyReferenceInterfaceRegistrationScalar? = {
        PropertyReferenceInterfaceRegistrationScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceInterfaceRegistration(
        methodKind: UInt8,
        setterAvailable: UInt8,
        implementationReturnsString: UInt8,
        interfaceSignatureAvailable: UInt8
    ) -> UInt8? {
        propertyReferenceInterfaceRegistrationScalar?.call(
            PropertyReferenceInterfaceRegistrationInput(
                methodKind: methodKind,
                setterAvailable: setterAvailable,
                implementationReturnsString: implementationReturnsString,
                interfaceSignatureAvailable: interfaceSignatureAvailable
            )
        )?.tag
    }
}
