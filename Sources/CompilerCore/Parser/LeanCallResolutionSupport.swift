import Foundation

/// Typed Swift facade for the Lean contextual compound-assignment planner.
/// Sema supplies oracle facts; Lean owns the gate, convergence, and diagnostic
/// restoration decisions.
enum LeanCompoundContextualArgumentPlanner {
    enum ProjectionKind: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
    }

    struct ProjectionFact: Equatable {
        let original: ProjectionKind
        let expected: ProjectionKind
        let payloadContainsNothing: Bool
        let projectionsEqual: Bool
    }

    struct CandidateFacts: Equatable {
        let hasUnarySignature: Bool
        let hasParameterType: Bool
        let typeVariableFree: Bool
        let hasConcreteExpectedType: Bool
        let hasClassTypePair: Bool
        let expectedType: TypeID?
        let projections: [ProjectionFact]
    }

    struct ExpectedPlan: Equatable {
        let hasUniqueExpected: Bool
        let expectedType: TypeID?
    }

    static func gate(
        isInferableNestedCall: Bool,
        originalIsError: Bool,
        originalContainsNothing: Bool,
        hasCandidates: Bool,
        originalResolutionClean: Bool
    ) -> LeanParser.CompoundContextualGateDecision {
        requireLeanResult(LeanParser.compoundContextualGate(
            isInferableNestedCall: isInferableNestedCall,
            originalIsError: originalIsError,
            originalContainsNothing: originalContainsNothing,
            hasCandidates: hasCandidates,
            originalResolutionClean: originalResolutionClean
        ))
    }

    /// Expected-plan word layout: bit flags and candidate count, then one row
    /// per candidate. Row flags use bit0 unary signature, bit1 parameter type,
    /// bit2 type-variable freedom, bit3 concrete expected type, and bit4 class
    /// pair. Each zipped projection contributes kind, kind, Nothing oracle, and
    /// exact-equality oracle words.
    static func expectedPlan(
        originalIsError: Bool,
        candidates: [CandidateFacts]
    ) -> ExpectedPlan {
        var words: [UInt64] = [originalIsError ? 1 : 0, UInt64(candidates.count)]
        for candidate in candidates {
            var flags: UInt64 = 0
            if candidate.hasUnarySignature { flags |= 1 }
            if candidate.hasParameterType { flags |= 2 }
            if candidate.typeVariableFree { flags |= 4 }
            if candidate.hasConcreteExpectedType { flags |= 8 }
            if candidate.hasClassTypePair { flags |= 16 }
            words.append(flags)
            words.append(encodedTypeID(candidate.expectedType))
            words.append(UInt64(candidate.projections.count))
            for projection in candidate.projections {
                words.append(projection.original.rawValue)
                words.append(projection.expected.rawValue)
                words.append(projection.payloadContainsNothing ? 1 : 0)
                words.append(projection.projectionsEqual ? 1 : 0)
            }
        }
        let result = requireLeanResult(LeanParser.compoundContextualExpectedPlan(words: words))
        return ExpectedPlan(hasUniqueExpected: result.hasUniqueExpected, expectedType: result.expectedType)
    }

    static func shouldRestoreDiagnostics(
        retryEmittedError: Bool,
        recoveredIsError: Bool,
        recoveredContainsError: Bool,
        hasRemovedDiagnostics: Bool
    ) -> Bool {
        requireLeanResult(LeanParser.compoundContextualDiagnosticRestore(
            retryEmittedError: retryEmittedError,
            recoveredIsError: recoveredIsError,
            recoveredContainsError: recoveredContainsError,
            hasRemovedDiagnostics: hasRemovedDiagnostics
        ))
    }

    private static func encodedTypeID(_ type: TypeID?) -> UInt64 {
        guard let type, type.rawValue >= 0 else { return 0 }
        return UInt64(UInt32(bitPattern: type.rawValue))
    }
}

enum LeanEnumEntryConstructorInitializationPlanner {
    static func defaultEvaluationOrder(
        parameterCount: Int,
        suppliedParameterIndices: [Int],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int]? {
        guard parameterCount >= 0,
              isVararg.count == parameterCount,
              hasDefault.count == parameterCount
        else { return nil }

        var suppliedParameters = Array(repeating: false, count: parameterCount)
        for index in suppliedParameterIndices {
            guard suppliedParameters.indices.contains(index) else { return nil }
            suppliedParameters[index] = true
        }
        return LeanParser.enumEntryConstructorDefaultEvaluationOrder(
            suppliedParameters: suppliedParameters,
            isVararg: isVararg,
            hasDefault: hasDefault
        )
    }

    static func authoritativeDefaultEvaluationOrder(
        parameterCount: Int,
        suppliedParameterIndices: [Int],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int] {
        requireLeanResult(defaultEvaluationOrder(
            parameterCount: parameterCount,
            suppliedParameterIndices: suppliedParameterIndices,
            isVararg: isVararg,
            hasDefault: hasDefault
        ))
    }
}

public enum LeanFloatingPointRangeContainsPlanner {
    public enum Plan: Equatable, Sendable {
        /// `x in a..b` / `x in a..<b` on a Float range with a Double operand.
        /// The JVM `in` intrinsic compares the promoted bounds
        /// (`a.toDouble() <= x && x <= b.toDouble()`), so the operand keeps its
        /// full Double precision at the boundary — a `value.toFloat()`
        /// membership check rounds edge Doubles onto the bound and disagrees.
        case promoteFloatBounds(endExclusive: Bool)
        case truncateValueToFloat
        case floatDirect
        case doubleDirect
    }

    public struct Input: Equatable, Sendable {
        public var elementType: TypeID?
        public var valueType: TypeID
        public var floatType: TypeID
        public var doubleType: TypeID
        public var rangeOperator: BinaryOp?

        public init(
            elementType: TypeID?,
            valueType: TypeID,
            floatType: TypeID,
            doubleType: TypeID,
            rangeOperator: BinaryOp?
        ) {
            self.elementType = elementType
            self.valueType = valueType
            self.floatType = floatType
            self.doubleType = doubleType
            self.rangeOperator = rangeOperator
        }
    }

    public struct Decision: Equatable, Sendable {
        public let plan: Plan?

        public init(plan: Plan?) {
            self.plan = plan
        }
    }

    private static func typeWord(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue))
    }

    public static func decision(_ input: Input) -> Decision? {
        let elementType = input.elementType
        guard let result = LeanParser.floatingPointRangeContainsDecision(
            FloatingPointRangeContainsInput(
                hasElementType: elementType != nil,
                elementType: elementType.map(typeWord) ?? 0,
                valueType: typeWord(input.valueType),
                floatType: typeWord(input.floatType),
                doubleType: typeWord(input.doubleType),
                rangeOperator: input.rangeOperator?.leanCode ?? 0
            )
        ) else { return nil }

        switch result.plan {
        case 0:
            return Decision(plan: nil)
        case 1:
            return Decision(plan: .floatDirect)
        case 2:
            return Decision(plan: .truncateValueToFloat)
        case 3:
            return Decision(plan: .doubleDirect)
        case 4:
            return Decision(plan: .promoteFloatBounds(endExclusive: false))
        case 5:
            return Decision(plan: .promoteFloatBounds(endExclusive: true))
        default:
            return nil
        }
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }

    public static func authoritativePlan(_ input: Input) -> Plan? {
        authoritativeDecision(input).plan
    }
}

/// Swift-facing facade for the integer literal expected-type selection rules
/// proved in ParserProofs.IndexedLiteralExpectedType: the contextual
/// adaptation of a literal index to the sole eligible get()/set() candidate's
/// non-Int integer primitive parameter, and the source-element adaptation of
/// a literal written through a direct unchecked Array<Any> view.
public enum LeanIndexedLiteralExpectedTypePlanner {
    /// One-based wire tags in the declaration order of PrimitiveType; zero is
    /// reserved for the absent or non-primitive fact.
    public static func tag(of primitive: PrimitiveType) -> UInt8 {
        primitive.transportOrdinal + 1
    }

    /// Candidate row word layout: bits 0-7 the primitive tag of the
    /// non-nullable parameter type at the indexed position, bit 8 the
    /// signature presence flag, bits 16-63 the declared parameter count.
    public static func packCandidateRow(primitiveTag: UInt8, hasSignature: Bool, parameterCount: Int) -> UInt64 {
        UInt64(primitiveTag)
            | (hasSignature ? UInt64(1) << 8 : 0)
            | (UInt64(parameterCount) << 16)
    }

    /// Returns the wire tag of the primitive the literal index adapts to, or
    /// zero when the literal keeps its default type.
    public static func contextualExpectedTag(isLiteral: Bool, parameterIndex: Int, rows: [UInt64]) -> UInt8 {
        guard let expected = LeanParser.contextualIndexLiteralDecision(
            rows: rows, parameterIndex: UInt64(parameterIndex), isLiteral: isLiteral
        ) else {
            preconditionFailure("LeanIndexedLiteralExpectedTypePlanner did not return a valid result")
        }
        return expected.map { $0.rawValue + 1 } ?? 0
    }

    /// Returns the wire tag of the source element primitive the written
    /// literal adapts to, or zero when no view adaptation applies.
    public static func uncheckedViewExpectedTag(
        valueIsLiteral: Bool,
        receiverIsUnsafeCast: Bool,
        castOperandHasType: Bool,
        sourceIsKotlinArray: Bool,
        sourcePrimitiveTag: UInt8,
        viewIsKotlinArray: Bool,
        viewElementIsNonNullAny: Bool
    ) -> UInt8 {
        let sourcePrimitive = sourcePrimitiveTag == 0
            ? nil
            : LeanBindings.IndexedLiteralExpectedType.PrimitiveKind(rawValue: sourcePrimitiveTag - 1)
        guard let expected = LeanParser.uncheckedArrayViewLiteralDecision(.init(
            valueIsLiteral: valueIsLiteral,
            receiverIsUnsafeCast: receiverIsUnsafeCast,
            castOperandHasType: castOperandHasType,
            sourceIsKotlinArray: sourceIsKotlinArray,
            sourcePrimitive: sourcePrimitive,
            viewIsKotlinArray: viewIsKotlinArray,
            viewElementIsNonNullAny: viewElementIsNonNullAny
        )) else {
            preconditionFailure("LeanIndexedLiteralExpectedTypePlanner did not return a valid result")
        }
        return expected.map { $0.rawValue + 1 } ?? 0
    }
}

enum LeanInterfaceMethodSelectionPlanner {
    static func selection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?]? {
        let keyCount = rows.count
        var input: [UInt64] = [UInt64(keyCount), UInt64(ownerCount)]
        for row in rows {
            for present in row {
                input.append(present ? 1 : 0)
            }
        }
        guard let output = LeanParser.interfaceMethodSelection(input, keyCount: keyCount),
              output.count == keyCount
        else { return nil }
        return output.map { $0 == UInt64.max ? nil : Int($0) }
    }

    static func authoritativeSelection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?] {
        requireLeanResult(selection(presenceMatrix: rows, ownerCount: ownerCount))
    }
}

enum LeanOverrideDefaultProviderPlanner {
    struct Graph {
        var hasDefault: [Bool]
        var isOverride: [Bool]
        var candidates: [[Int]]
    }

    static func resolve(graph: Graph, roots: [Int]) -> [Int?]? {
        var input: [UInt64] = [UInt64(graph.hasDefault.count), UInt64(roots.count)]
        input.append(contentsOf: roots.map { UInt64($0) })
        for node in 0 ..< graph.hasDefault.count {
            var flags: UInt64 = 0
            if graph.hasDefault[node] { flags |= 1 }
            if graph.isOverride[node] { flags |= 2 }
            input.append(flags)
            input.append(UInt64(graph.candidates[node].count))
            input.append(contentsOf: graph.candidates[node].map { UInt64($0) })
        }
        guard let output = LeanParser.overrideDefaultProvider(input, rootCount: roots.count),
              output.count == roots.count
        else { return nil }
        return output.map { $0 == UInt64.max ? nil : Int($0) }
    }

    static func authoritativeResolve(graph: Graph, roots: [Int]) -> [Int?] {
        requireLeanResult(resolve(graph: graph, roots: roots))
    }
}

public enum LeanPropertyAccessorSlotPlanner {
    public struct Input: Equatable {
        public let mutable: Bool
        public let inheritedGetterSlot: Int?
        public let inheritedSetterSlot: Int?

        public init(mutable: Bool, inheritedGetterSlot: Int?, inheritedSetterSlot: Int?) {
            self.mutable = mutable
            self.inheritedGetterSlot = inheritedGetterSlot
            self.inheritedSetterSlot = inheritedSetterSlot
        }
    }

    public struct Assignment: Equatable {
        public let getterSlot: Int
        public let setterSlot: Int?
    }

    public struct Plan: Equatable {
        public let assignments: [Assignment]
        public let nextSlot: Int
    }

    public static func plan(properties: [Input], startSlot: Int) -> Plan? {
        guard startSlot >= 0, let startWord = UInt64(exactly: startSlot),
              let countWord = UInt64(exactly: properties.count)
        else { return nil }
        var input: [UInt64] = [startWord, countWord]
        for property in properties {
            guard let getterWord = encodeOptionalSlot(property.inheritedGetterSlot),
                  let setterWord = encodeOptionalSlot(property.inheritedSetterSlot)
            else { return nil }
            input.append(property.mutable ? 1 : 0)
            input.append(getterWord)
            input.append(setterWord)
        }
        guard let output = LeanParser.propertyAccessorSlotPlan(input, propertyCount: properties.count),
              output.count == 1 + properties.count * 2,
              let nextSlot = Int(exactly: output[0])
        else { return nil }
        var assignments: [Assignment] = []
        assignments.reserveCapacity(properties.count)
        for index in 0 ..< properties.count {
            let base = 1 + index * 2
            guard let getterSlot = Int(exactly: output[base]),
                  let setterSlot = decodeOptionalSlot(output[base + 1])
            else { return nil }
            assignments.append(Assignment(getterSlot: getterSlot, setterSlot: setterSlot))
        }
        return Plan(assignments: assignments, nextSlot: nextSlot)
    }

    private static func encodeOptionalSlot(_ slot: Int?) -> UInt64? {
        guard let slot else { return 0 }
        guard slot >= 0, slot < Int.max, let encoded = UInt64(exactly: slot + 1) else { return nil }
        return encoded
    }

    private static func decodeOptionalSlot(_ word: UInt64) -> Int?? {
        if word == 0 { return .some(nil) }
        guard let encoded = Int(exactly: word), encoded > 0 else { return nil }
        return .some(encoded - 1)
    }
}

public enum LeanSafeMemberCallPlanner {
    public enum Strategy: UInt64 {
        case lateinitIsInitialized = 0
        case scopeFunction = 1
        case constFold = 2
        case defaultDispatch = 3
    }

    public static func decide(
        isLateinitForm: Bool,
        isScopeFunction: Bool,
        hasNoArgs: Bool,
        isConstCallee: Bool,
        receiverNonNullable: Bool
    ) -> Strategy {
        guard let strategy = LeanParser.safeMemberCallStrategy(
            lateinitForm: isLateinitForm, scopeFunction: isScopeFunction,
            noArgs: hasNoArgs, constCallee: isConstCallee,
            receiverNonNullable: receiverNonNullable
        ) else {
            preconditionFailure("LeanSafeMemberCallPlanner did not return a valid result")
        }
        return switch strategy {
        case .lateinitIsInitialized: .lateinitIsInitialized
        case .scopeFunction: .scopeFunction
        case .constFold: .constFold
        case .defaultDispatch: .defaultDispatch
        }
    }
}

public enum LeanUnnamedInternalFunctionResolver {
    public enum Decision: Equatable, Sendable {
        case selected(Int)
        case unresolved
    }

    public static func select(
        argumentTypes: [TypeID?],
        candidates: [[TypeID]]
    ) -> Decision? {
        guard candidates.allSatisfy({ $0.count == argumentTypes.count }) else {
            return nil
        }

        let argumentWords = argumentTypes.flatMap { type -> [UInt64] in
            guard let type else {
                return [0, 0]
            }
            return [1, UInt64(UInt32(bitPattern: type.rawValue))]
        }
        let candidateWords = candidates.flatMap { parameters in
            parameters.map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        }
        let words = [UInt64(argumentTypes.count), UInt64(candidates.count)]
            + argumentWords + candidateWords

        guard let result = LeanParser.runScan(
            UnnamedInternalFunctionResolutionInput(words: words)
        ), result.valid == 1 else {
            return nil
        }
        guard result.selectedIndexPlusOne > 0 else {
            return .unresolved
        }
        let index = result.selectedIndexPlusOne - 1
        guard index < UInt64(candidates.count) else {
            return nil
        }
        return .selected(Int(index))
    }
}

public enum LeanVirtualCallPlanner {
    public enum Dispatch: Equatable {
        case vtable(slot: Int)
        case itable(interfaceSlot: Int, methodSlot: Int)
        case itableDynamic(interfaceType: Int64, methodSlot: Int)

        var encoded: (kind: UInt64, slot0: UInt64, slot1: UInt64)? {
            switch self {
            case let .vtable(slot):
                guard let slot = UInt64(exactly: slot) else { return nil }
                return (0, slot, 0)
            case let .itable(interfaceSlot, methodSlot):
                guard let interfaceSlot = UInt64(exactly: interfaceSlot),
                      let methodSlot = UInt64(exactly: methodSlot)
                else { return nil }
                return (1, interfaceSlot, methodSlot)
            case let .itableDynamic(interfaceType, methodSlot):
                let interfaceTypeBits = UInt64(bitPattern: interfaceType)
                guard let methodSlot = UInt64(exactly: methodSlot)
                else { return nil }
                return (2, interfaceTypeBits, methodSlot)
            }
        }
    }

    public struct Plan {
        public let dispatch: Dispatch
        public let argumentPositions: [Int]
        public let thrownChannelPosition: Int?
    }

    private static func decodedDispatch(kind: UInt64, slot0: UInt64, slot1: UInt64) -> Dispatch? {
        switch kind {
        case 0:
            guard let slot = Int(exactly: slot0) else { return nil }
            return .vtable(slot: slot)
        case 1:
            guard let interfaceSlot = Int(exactly: slot0),
                  let methodSlot = Int(exactly: slot1)
            else { return nil }
            return .itable(interfaceSlot: interfaceSlot, methodSlot: methodSlot)
        case 2:
            guard let methodSlot = Int(exactly: slot1) else { return nil }
            return .itableDynamic(interfaceType: Int64(bitPattern: slot0), methodSlot: methodSlot)
        default:
            return nil
        }
    }

    public static func plan(argumentCount: Int, dispatch: Dispatch, appendThrownChannel: Bool) -> Plan? {
        guard argumentCount >= 0, let encoded = dispatch.encoded else { return nil }
        let input: [UInt64] = [UInt64(argumentCount), encoded.kind, encoded.slot0, encoded.slot1, appendThrownChannel ? 1 : 0]
        guard let output = LeanParser.virtualCallPlan(input, argumentCount: argumentCount),
              output.count == 5 + argumentCount,
              output[0] == UInt64(argumentCount),
              let decodedDispatch = decodedDispatch(kind: output[1], slot0: output[2], slot1: output[3])
        else { return nil }
        let thrownChannelPosition: Int?
        if output[4] == 0 {
            thrownChannelPosition = nil
        } else {
            guard let encodedPosition = Int(exactly: output[4]), encodedPosition > 0 else { return nil }
            thrownChannelPosition = encodedPosition - 1
        }
        var positions: [Int] = []
        positions.reserveCapacity(argumentCount)
        for word in output.dropFirst(5) {
            guard let position = Int(exactly: word) else { return nil }
            positions.append(position)
        }
        guard positions == Array(0 ..< argumentCount) else { return nil }
        return Plan(
            dispatch: decodedDispatch,
            argumentPositions: positions,
            thrownChannelPosition: thrownChannelPosition
        )
    }
}

public enum LeanComparableCharCompareToPlanner {
    public enum ReceiverShape: UInt64, Equatable, Sendable {
        case other = 0
        case directName = 1
        case nullAssertedName = 2
    }

    public enum Route: UInt64, Equatable, Sendable {
        case fallback = 0
        case directPrimitiveCompare = 1
        case nullMergedPrimitiveCompare = 2
    }

    public struct Input: Equatable, Sendable {
        public var singleArgument: Bool
        public var compareToName: Bool
        public var knownComparableCallee: Bool
        public var receiverShape: ReceiverShape
        public var receiverNonEscaping: Bool
        public var safeCall: Bool
        public var receiverNullable: Bool

        public init(
            singleArgument: Bool,
            compareToName: Bool,
            knownComparableCallee: Bool,
            receiverShape: ReceiverShape,
            receiverNonEscaping: Bool,
            safeCall: Bool,
            receiverNullable: Bool
        ) {
            self.singleArgument = singleArgument
            self.compareToName = compareToName
            self.knownComparableCallee = knownComparableCallee
            self.receiverShape = receiverShape
            self.receiverNonEscaping = receiverNonEscaping
            self.safeCall = safeCall
            self.receiverNullable = receiverNullable
        }
    }

    public struct Decision: Equatable, Sendable {
        public let route: Route
        public let unwrapsReceiver: Bool
        public let usesNullableResult: Bool
        public let defersArgumentEvaluation: Bool
    }

    public static func decision(_ input: Input) -> Decision? {
        let shape: LeanBindings.ComparableCharCompareTo.ReceiverShape = switch input.receiverShape {
        case .other: .other
        case .directName: .directName
        case .nullAssertedName: .nullAssertedName
        }
        guard let encoded = LeanParser.comparableCharCompareToDecision(.init(
            singleArgument: input.singleArgument,
            compareToName: input.compareToName,
            knownComparableCallee: input.knownComparableCallee,
            receiverShape: shape,
            receiverNonEscaping: input.receiverNonEscaping,
            safeCall: input.safeCall,
            receiverNullable: input.receiverNullable
        )) else {
            return nil
        }
        let route: Route = switch encoded.route {
        case .fallback: .fallback
        case .directPrimitiveCompare: .directPrimitiveCompare
        case .nullMergedPrimitiveCompare: .nullMergedPrimitiveCompare
        }
        return Decision(
            route: route,
            unwrapsReceiver: encoded.unwrapReceiver,
            usesNullableResult: encoded.nullableResult,
            defersArgumentEvaluation: encoded.deferArgument
        )
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}
