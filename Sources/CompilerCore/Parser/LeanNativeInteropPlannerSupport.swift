import Foundation

public struct LeanNativeAssignmentTargetPlan: Sendable {
    // Lean instruction rows contain at most two ordered targets. Keep those
    // inline for Native liveness rather than allocating an array per row.
    fileprivate enum Row: Sendable {
        case none
        case one(KIRExprID)
        case two(KIRExprID, KIRExprID)

        func forEach(_ visit: (KIRExprID) -> Void) {
            switch self {
            case .none: break
            case let .one(first): visit(first)
            case let .two(first, second):
                visit(first)
                visit(second)
            }
        }
    }

    fileprivate let rows: [Row]
    public let firstSeenTargets: [KIRExprID]

    public var targetsByInstruction: [[KIRExprID]] {
        rows.map { row in
            switch row {
            case .none: []
            case let .one(first): [first]
            case let .two(first, second): [first, second]
            }
        }
    }

    package func forEachTarget(at index: Int, _ visit: (KIRExprID) -> Void) {
        rows[index].forEach(visit)
    }
}

public enum LeanNativeAssignmentTargetPlanner {
    public static func plan(_ body: [KIRInstruction]) -> LeanNativeAssignmentTargetPlan {
        let (recordCount, overflow) = body.count.multipliedReportingOverflow(by: 3)
        guard !overflow, recordCount < Int.max else {
            preconditionFailure("Native assignment-target input is too large")
        }

        var input: [UInt64] = [UInt64(body.count)]
        input.reserveCapacity(recordCount + 1)
        for instruction in body {
            switch instruction {
            case let .constValue(result, _),
                 let .binary(_, _, _, result),
                 let .unary(_, _, result),
                 let .nullAssert(_, result),
                 let .loadGlobal(result, _):
                input.append(1)
                input.append(encode(result))
                input.append(.max)
            case let .call(_, _, _, result, _, thrownResult, _, _):
                input.append(2)
                input.append(encode(result))
                input.append(encode(thrownResult))
            case let .virtualCall(_, _, _, _, result, _, thrownResult, _):
                input.append(4)
                input.append(encode(result))
                input.append(encode(thrownResult))
            case let .copy(_, to):
                input.append(3)
                input.append(encode(to))
                input.append(.max)
            case .nop, .beginBlock, .endBlock, .label, .jump, .jumpIfEqual,
                 .jumpIfNotNull, .storeGlobal, .rethrow, .returnIfEqual, .returnUnit,
                 .returnValue, .nonLocalReturn, .beginNonLocalReturnScope,
                 .endNonLocalReturnScope, .resumeNonLocalReturn, .beginFinallyCleanup,
                 .endFinallyCleanup, .beginFinallyGuard, .endFinallyGuard:
                input.append(0)
                input.append(.max)
                input.append(.max)
            }
        }

        let (expandedOutputCapacity, expandedOutputOverflow) = body.count.multipliedReportingOverflow(by: 5)
        guard !expandedOutputOverflow,
              expandedOutputCapacity <= Int.max - 2,
              let output = LeanParser.nativeAssignmentTargets(
                  input, outputCapacity: expandedOutputCapacity + 2
              ),
              output.count >= 2,
              output[0] == UInt64(body.count)
        else {
            preconditionFailure("Lean native assignment-target planner is unavailable or rejected its input")
        }

        var offset = 1
        var rows: [LeanNativeAssignmentTargetPlan.Row] = []
        rows.reserveCapacity(body.count)
        for _ in body {
            guard offset < output.count else {
                preconditionFailure("Lean native assignment-target plan ended inside its instruction table")
            }
            let count = Int(output[offset])
            offset += 1
            guard count <= 2, count <= output.count - offset else {
                preconditionFailure("Lean native assignment-target plan has an invalid instruction row")
            }
            if count == 0 {
                rows.append(.none)
            } else {
                guard let first = decode(output[offset]) else {
                    preconditionFailure("Lean native assignment-target plan contains an invalid expression ID")
                }
                if count == 1 {
                    rows.append(.one(first))
                } else {
                    guard let second = decode(output[offset + 1]) else {
                        preconditionFailure("Lean native assignment-target plan contains an invalid expression ID")
                    }
                    rows.append(.two(first, second))
                }
            }
            offset += count
        }

        guard offset < output.count else {
            preconditionFailure("Lean native assignment-target plan is missing its first-seen table")
        }
        let firstSeenCount = Int(output[offset])
        offset += 1
        guard firstSeenCount <= output.count - offset else {
            preconditionFailure("Lean native assignment-target plan has an invalid first-seen table")
        }
        let firstSeenTargets = output[offset ..< offset + firstSeenCount].compactMap(decode)
        guard firstSeenTargets.count == firstSeenCount, offset + firstSeenCount == output.count else {
            preconditionFailure("Lean native assignment-target plan has trailing or invalid words")
        }
        return LeanNativeAssignmentTargetPlan(
            rows: rows,
            firstSeenTargets: firstSeenTargets
        )
    }

    private static func encode(_ id: KIRExprID?) -> UInt64 {
        guard let id else { return .max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    private static func encode(_ id: KIRExprID) -> UInt64 {
        UInt64(UInt32(bitPattern: id.rawValue))
    }

    private static func decode(_ word: UInt64) -> KIRExprID? {
        guard word <= UInt64(UInt32.max) else { return nil }
        return KIRExprID(rawValue: Int32(bitPattern: UInt32(word)))
    }
}

public enum LeanNativeSymbolRefResolutionPlanner {
    public enum Candidate: UInt8, Sendable {
        case zero = 0
        case parameter = 1
        case internalFunction = 2
        case global = 3
        case externalFunction = 4
    }

    public enum FailureAction: UInt8, Sendable {
        case continueSearch = 1
        case returnZero = 2
    }

    public struct Plan: Equatable, Sendable {
        public let candidate: Candidate
        public let failureAction: FailureAction
    }

    public static func authoritativePlan(
        hasParameter: Bool,
        hasInternalFunction: Bool,
        hasGlobal: Bool,
        hasExternalFunction: Bool
    ) -> Plan {
        let key = (hasParameter ? 1 : 0)
            | (hasInternalFunction ? 2 : 0)
            | (hasGlobal ? 4 : 0)
            | (hasExternalFunction ? 8 : 0)
        return plans[key]
    }

    private static let plans: [Plan] = (UInt8(0) ..< UInt8(16)).map { key in
        guard let result = LeanParser.nativeSymbolRefResolution(
            hasParameter: (key & 1) != 0,
            hasInternalFunction: ((key >> 1) & 1) != 0,
            hasGlobal: ((key >> 2) & 1) != 0,
            hasExternalFunction: ((key >> 3) & 1) != 0
        ) else {
            preconditionFailure("Lean native symbol reference resolution returned an invalid plan")
        }
        let candidate: Candidate = switch result.candidate {
        case .zero: .zero
        case .parameter: .parameter
        case .internalFunction: .internalFunction
        case .global: .global
        case .externalFunction: .externalFunction
        }
        let failureAction: FailureAction = switch result.failureAction {
        case .continueSearch: .continueSearch
        case .returnZero: .returnZero
        }
        return Plan(candidate: candidate, failureAction: failureAction)
    }
}

public enum LeanExternalCalleePlanner {
    package static let canonicalStringLengthName = "__kk_string_struct_get_length"

    public enum CalleeKind: UInt64 {
        case ordinary = 0
        case stringLength = 1
        case bitwiseAnd = 2
        case bitwiseOr = 3
        case bitwiseXor = 4
        case doubleRoundToInt = 5
        case floatRoundToInt = 6
        case doubleRoundToLong = 7
        case floatRoundToLong = 8
        case assert = 9
        case assertLazy = 10
    }

    public enum PrimitiveAlias: UInt64 {
        case none = 0
        case bitwiseAnd = 1
        case bitwiseOr = 2
        case bitwiseXor = 3
        case doubleRoundToInt = 4
        case floatRoundToInt = 5
        case doubleRoundToLong = 6
        case floatRoundToLong = 7
        case preconditionAssert = 8
        case preconditionAssertLazy = 9

        public var runtimeName: String {
            switch self {
            case .none: ""
            case .bitwiseAnd: "kk_bitwise_and"
            case .bitwiseOr: "kk_bitwise_or"
            case .bitwiseXor: "kk_bitwise_xor"
            case .doubleRoundToInt: "kk_double_roundToInt"
            case .floatRoundToInt: "kk_float_roundToInt"
            case .doubleRoundToLong: "kk_double_roundToLong"
            case .floatRoundToLong: "kk_float_roundToLong"
            case .preconditionAssert: "kk_precondition_assert"
            case .preconditionAssertLazy: "kk_precondition_assert_lazy"
            }
        }
    }

    public static func kind(for calleeName: String) -> CalleeKind {
        switch calleeName {
        case "length", "__kk_string_struct_get_length", "kk_string_struct_get_length":
            .stringLength
        case "and": .bitwiseAnd
        case "or": .bitwiseOr
        case "xor": .bitwiseXor
        case "__doubleRoundToInt": .doubleRoundToInt
        case "__floatRoundToInt": .floatRoundToInt
        case "__doubleRoundToLong": .doubleRoundToLong
        case "__floatRoundToLong": .floatRoundToLong
        case "__assert": .assert
        case "__assertLazy": .assertLazy
        default: .ordinary
        }
    }

    public static func effectiveEntryKey(
        rawKey: UInt64,
        canonicalStringLengthKey: UInt64,
        kind: CalleeKind,
        argumentCount: Int
    ) -> UInt64? {
        LeanParser.externalCalleeEntryKey(
            rawKey: rawKey,
            canonicalStringLengthKey: canonicalStringLengthKey,
            kind: kind.rawValue,
            argumentCount: argumentCount
        )
    }

    public enum EntrySelection {
        case raw
        case canonicalStringLength
    }

    public static func selectEntry(
        kind: CalleeKind,
        argumentCount: Int
    ) -> EntrySelection? {
        guard let key = effectiveEntryKey(
            rawKey: 0,
            canonicalStringLengthKey: 1,
            kind: kind,
            argumentCount: argumentCount
        ) else { return nil }
        return switch key {
        case 0: .raw
        case 1: .canonicalStringLength
        default: nil
        }
    }

    package static func maxArgumentCounts(
        for calls: some Sequence<(name: String, argumentCount: Int)>
    ) -> [String: Int]? {
        var names = [canonicalStringLengthName]
        var entries = [canonicalStringLengthName: (key: UInt64(0), kind: CalleeKind.stringLength)]
        var input: [UInt64] = []
        for (name, argumentCount) in calls where !name.isEmpty {
            guard let count = UInt64(exactly: argumentCount) else { return nil }
            let entry: (key: UInt64, kind: CalleeKind)
            if let existing = entries[name] {
                entry = existing
            } else {
                entry = (UInt64(names.count), kind(for: name))
                entries[name] = entry
                names.append(name)
            }
            input.append(entry.key)
            input.append(entry.kind.rawValue)
            input.append(count)
        }
        guard !input.isEmpty else { return [:] }
        guard let output = LeanParser.externalCalleeMaxArgumentCounts(input, outputCapacity: names.count * 2)
        else { return nil }

        var maxima: [String: Int] = [:]
        maxima.reserveCapacity(output.count / 2)
        for index in stride(from: 0, to: output.count, by: 2) {
            guard output[index] < UInt64(names.count),
                  let count = Int(exactly: output[index + 1])
            else { return nil }
            let name = names[Int(output[index])]
            maxima[name] = count
        }
        return maxima
    }

    public static func primitiveAlias(
        for kind: CalleeKind,
        hasValidResolvedSymbol: Bool
    ) -> PrimitiveAlias? {
        let leanKind: LeanBindings.ExternalCalleeNames.CalleeKind = switch kind {
        case .ordinary: .ordinary
        case .stringLength: .stringLength
        case .bitwiseAnd: .bitwiseAnd
        case .bitwiseOr: .bitwiseOr
        case .bitwiseXor: .bitwiseXor
        case .doubleRoundToInt: .doubleRoundToInt
        case .floatRoundToInt: .floatRoundToInt
        case .doubleRoundToLong: .doubleRoundToLong
        case .floatRoundToLong: .floatRoundToLong
        case .assert: .assert
        case .assertLazy: .assertLazy
        }
        guard let alias = LeanParser.externalCalleePrimitiveAlias(
            kind: leanKind,
            hasValidResolvedSymbol: hasValidResolvedSymbol
        ) else { return nil }
        return switch alias {
        case .none: PrimitiveAlias.none
        case .bitwiseAnd: .bitwiseAnd
        case .bitwiseOr: .bitwiseOr
        case .bitwiseXor: .bitwiseXor
        case .doubleRoundToInt: .doubleRoundToInt
        case .floatRoundToInt: .floatRoundToInt
        case .doubleRoundToLong: .doubleRoundToLong
        case .floatRoundToLong: .floatRoundToLong
        case .preconditionAssert: .preconditionAssert
        case .preconditionAssertLazy: .preconditionAssertLazy
        }
    }
}

public enum LeanExternalPhysicalSignaturePlanner {
    public enum ABIKind: UInt64, Equatable {
        case other = 0
        case handle = 1
        case intptr = 2
    }

    public enum TypeResolution: UInt64, Equatable {
        case original = 0
        case any = 1
        case int = 2
    }

    public enum PhysicalKind: UInt64, Equatable {
        case word = 0
        case stringAggregate = 1
        case outPointer = 2
    }

    public struct ParameterInput: Equatable {
        public let logicalStringAggregate: Bool
        public let isVararg: Bool
        public let abiKind: ABIKind

        public init(logicalStringAggregate: Bool, isVararg: Bool, abiKind: ABIKind) {
            self.logicalStringAggregate = logicalStringAggregate
            self.isVararg = isVararg
            self.abiKind = abiKind
        }
    }

    public struct Input: Equatable {
        public let parameters: [ParameterInput]
        public let hasRuntimeSpec: Bool
        public let abiParameterCountMatches: Bool
        public let isRawNumericComparisonHelper: Bool
        public let appendThrownChannel: Bool
        public let returnConversionLogicalStringAggregate: Bool
        public let returnFallbackLogicalStringAggregate: Bool
        public let returnABIKind: ABIKind

        public init(
            parameters: [ParameterInput],
            hasRuntimeSpec: Bool,
            abiParameterCountMatches: Bool,
            isRawNumericComparisonHelper: Bool,
            appendThrownChannel: Bool,
            returnConversionLogicalStringAggregate: Bool,
            returnFallbackLogicalStringAggregate: Bool,
            returnABIKind: ABIKind
        ) {
            self.parameters = parameters
            self.hasRuntimeSpec = hasRuntimeSpec
            self.abiParameterCountMatches = abiParameterCountMatches
            self.isRawNumericComparisonHelper = isRawNumericComparisonHelper
            self.appendThrownChannel = appendThrownChannel
            self.returnConversionLogicalStringAggregate = returnConversionLogicalStringAggregate
            self.returnFallbackLogicalStringAggregate = returnFallbackLogicalStringAggregate
            self.returnABIKind = returnABIKind
        }
    }

    public struct Plan: Equatable {
        public let physicalParameterKinds: [PhysicalKind]
        public let physicalReturnKind: PhysicalKind
        public let parameterResolutions: [TypeResolution]
        public let returnResolution: TypeResolution
    }

    private static func boolWord(_ value: Bool) -> UInt64 {
        value ? 1 : 0
    }

    public static func plan(_ input: Input) -> Plan? {
        let parameters = input.parameters
        let physicalCount = parameters.count + (input.appendThrownChannel ? 1 : 0)
        let outputCapacity = 3 + physicalCount + parameters.count
        var serialized: [UInt64] = [
            UInt64(parameters.count),
            boolWord(input.hasRuntimeSpec),
            boolWord(input.abiParameterCountMatches),
            boolWord(input.isRawNumericComparisonHelper),
            boolWord(input.appendThrownChannel),
            boolWord(input.returnConversionLogicalStringAggregate),
            boolWord(input.returnFallbackLogicalStringAggregate),
            input.returnABIKind.rawValue,
        ]
        for parameter in parameters {
            serialized.append(boolWord(parameter.logicalStringAggregate))
            serialized.append(boolWord(parameter.isVararg))
            serialized.append(parameter.abiKind.rawValue)
        }
        guard let output = LeanParser.externalPhysicalSignaturePlan(serialized, outputCapacity: outputCapacity),
              output.count == outputCapacity,
              output[0] == UInt64(physicalCount),
              let returnResolution = TypeResolution(rawValue: output[1]),
              let physicalReturnKind = PhysicalKind(rawValue: output[2])
        else {
            return nil
        }
        let physicalParameterKinds = output[3..<(3 + physicalCount)].compactMap(PhysicalKind.init(rawValue:))
        guard physicalParameterKinds.count == physicalCount else {
            return nil
        }
        let resolutionStart = 3 + physicalCount
        let parameterResolutions = output[resolutionStart..<output.count].compactMap(TypeResolution.init(rawValue:))
        guard parameterResolutions.count == parameters.count else {
            return nil
        }
        return Plan(
            physicalParameterKinds: physicalParameterKinds,
            physicalReturnKind: physicalReturnKind,
            parameterResolutions: parameterResolutions,
            returnResolution: returnResolution
        )
    }
}

public enum LeanCallableInvokeABIPlanner {
    public enum Selection: Equatable, Sendable {
        case fallback
        case regular(arity: Int)
        case suspend(arity: Int)

        init?(family: UInt8, arity: UInt8) {
            switch family {
            case 0 where arity == 0:
                self = .fallback
            case 1 where arity <= 22:
                self = .regular(arity: Int(arity))
            case 2 where arity <= 6:
                self = .suspend(arity: Int(arity))
            default:
                return nil
            }
        }

        public var runtimeName: String? {
            switch self {
            case .fallback:
                nil
            case .regular(let arity) where arity == 0:
                "kk_function_invoke_0"
            case .regular(let arity) where arity == 1:
                "kk_function_invoke"
            case .regular(let arity) where arity >= 2 && arity <= 22:
                "kk_function_invoke_\(arity)"
            case .suspend(let arity) where arity == 0:
                "kk_suspend_function_invoke_0"
            case .suspend(let arity) where arity == 1:
                "kk_suspend_function_invoke"
            case .suspend(let arity) where arity >= 2 && arity <= 6:
                "kk_suspend_function_invoke_\(arity)"
            default:
                nil
            }
        }
    }

    public static func selection(
        contextReceiverCount: Int,
        valueParameterCount: Int,
        hasExtensionReceiver: Bool,
        isSuspend: Bool
    ) -> Selection? {
        guard let contextCount = UInt64(exactly: contextReceiverCount),
              let parameterCount = UInt64(exactly: valueParameterCount),
              let output = LeanParser.callableInvokeABISelection(.init(
                  contextReceiverCount: contextCount,
                  valueParameterCount: parameterCount,
                  hasExtensionReceiver: hasExtensionReceiver ? 1 : 0,
                  isSuspend: isSuspend ? 1 : 0
              ))
        else { return nil }
        return Selection(family: output.family, arity: output.arity)
    }

    public static func authoritativeSelection(
        contextReceiverCount: Int,
        valueParameterCount: Int,
        hasExtensionReceiver: Bool,
        isSuspend: Bool
    ) -> Selection {
        requireLeanResult(selection(
            contextReceiverCount: contextReceiverCount,
            valueParameterCount: valueParameterCount,
            hasExtensionReceiver: hasExtensionReceiver,
            isSuspend: isSuspend
        ))
    }
}
