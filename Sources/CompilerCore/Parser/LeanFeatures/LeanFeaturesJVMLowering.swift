import Foundation

// MARK: - JVMPlans

struct JVMArgumentMappingFacts {
    let contextIndex: Int?
    let parameterIndex: Int?
    let labelParameterIndex: Int?
}

enum JVMArgumentMappingSelection: Equatable {
    case value(Int)
    case vararg(Int)
    case context(Int)
    case invalidContext
    case invalidValue
}

extension LeanParser {
    /// Selects JVM context and value parameter slots in source argument order.
    static func jvmArgumentMappingPlan(
        contextParameterCount: Int,
        valueParameterCount: Int,
        varargIndex: Int?,
        arguments: [JVMArgumentMappingFacts]
    ) -> [JVMArgumentMappingSelection]? {
        guard contextParameterCount >= 0,
              valueParameterCount >= 0,
              arguments.count <= (Int.max - 1) / 2,
              varargIndex.map({ $0 >= 0 && $0 < Int.max }) ?? true
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(arguments.count * 27)
        for argument in arguments {
            append(argument.contextIndex, to: &bytes)
            append(argument.parameterIndex, to: &bytes)
            append(argument.labelParameterIndex, to: &bytes)
        }

        guard let result = runScan(JVMArgumentMappingPlanInput(
            bytes: bytes,
            contextParameterCount: UInt64(contextParameterCount),
            valueParameterCount: UInt64(valueParameterCount),
            hasVararg: varargIndex == nil ? 0 : 1,
            varargIndexPlusOne: varargIndex.map { UInt64($0 + 1) } ?? 0,
            argumentCount: UInt64(arguments.count)
        )),
              result.words.first == UInt64(arguments.count),
              result.words.count == 1 + arguments.count * 2
        else { return nil }

        var selections: [JVMArgumentMappingSelection] = []
        selections.reserveCapacity(arguments.count)
        for index in arguments.indices {
            let action = result.words[1 + index * 2]
            let target = result.words[2 + index * 2]
            switch action {
            case 0:
                guard target < UInt64(valueParameterCount),
                      varargIndex != Int(target)
                else { return nil }
                selections.append(.value(Int(target)))
            case 1:
                guard target <= UInt64(Int.max),
                      varargIndex == Int(target)
                else { return nil }
                selections.append(.vararg(Int(target)))
            case 2:
                guard target < UInt64(contextParameterCount) else { return nil }
                selections.append(.context(Int(target)))
            case 3:
                selections.append(.invalidContext)
            case 4:
                selections.append(.invalidValue)
            default:
                return nil
            }
        }
        return selections
    }

    private static func append(_ index: Int?, to bytes: inout [UInt8]) {
        bytes.append(index == nil ? 0 : 1)
        let value: UInt64
        if let index, index >= 0 {
            value = UInt64(index)
        } else if index != nil {
            value = UInt64.max
        } else {
            value = 0
        }
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}

extension LeanParser {
    enum JVMBitIntrinsic: UInt8 {
        case floatToRawIntBits = 1
        case floatToIntBits = 2
        case doubleToRawLongBits = 3
        case doubleToLongBits = 4
        case intBitsToFloat = 5
        case longBitsToDouble = 6

        var takesArgument: Bool {
            self == .intBitsToFloat || self == .longBitsToDouble
        }

        var method: (owner: String, name: String, parameter: JVMValueType, result: JVMValueType) {
            switch self {
            case .floatToRawIntBits: ("java/lang/Float", "floatToRawIntBits", .float, .int)
            case .floatToIntBits: ("java/lang/Float", "floatToIntBits", .float, .int)
            case .doubleToRawLongBits: ("java/lang/Double", "doubleToRawLongBits", .double, .long)
            case .doubleToLongBits: ("java/lang/Double", "doubleToLongBits", .double, .long)
            case .intBitsToFloat: ("java/lang/Float", "intBitsToFloat", .int, .float)
            case .longBitsToDouble: ("java/lang/Double", "longBitsToDouble", .long, .double)
            }
        }
    }

    enum JVMBitIntrinsicOrigin: UInt8 {
        case synthetic = 0, bundledStdlib, residualStdlib, user, classpath
    }

    enum JVMBitIntrinsicReceiver: UInt8 {
        case other = 0, float, double
    }

    private typealias SelectJVMBitIntrinsic = @convention(c) (
        UnsafePointer<UInt8>?, Int, Int, UInt8, UInt8, UnsafePointer<UInt8>?, Int, Int, Int, UInt8
    ) -> UInt8

    private static let jvmBitIntrinsicEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_bit_intrinsic", as: SelectJVMBitIntrinsic.self
    )

    static func jvmBitIntrinsic(
        callee: [String], origin: JVMBitIntrinsicOrigin, receiver: JVMBitIntrinsicReceiver,
        companion: [String], argumentCount: Int, spread: Bool
    ) throws -> JVMBitIntrinsic? {
        let unavailable = JVMFrontendError(message: "The Lean JVM bit intrinsic planner is unavailable.")
        guard let entry = jvmBitIntrinsicEntry else { throw unavailable }
        var calleeName = callee.joined(separator: ".")
        var companionName = companion.joined(separator: ".")
        let tag = calleeName.withUTF8 { name in
            companionName.withUTF8 { companionName in
                entry(
                    name.baseAddress, name.count, callee.count, origin.rawValue, receiver.rawValue,
                    companionName.baseAddress, companionName.count, companion.count, argumentCount, spread ? 1 : 0
                )
            }
        }
        if tag == 0 { return nil }
        guard let intrinsic = JVMBitIntrinsic(rawValue: tag) else { throw unavailable }
        return intrinsic
    }
}

enum JVMCollectionAggregateOperation: UInt8 {
    case unknown = 0
    case sum = 1
    case average = 2
    case runningReduce = 3

    init(member: String) {
        switch member {
        case "sum": self = .sum
        case "average": self = .average
        case "runningReduce": self = .runningReduce
        default: self = .unknown
        }
    }
}

enum JVMCollectionAggregateOwner: UInt8 {
    case unavailable = 0
    case iterable = 1
    case collection = 2
    case list = 3
    case set = 4
    case arrayList = 5
    case intRange = 6
    case intProgression = 7
    case other = 8

    init(referenceName: String?) {
        switch referenceName {
        case "java/lang/Iterable": self = .iterable
        case "java/util/Collection": self = .collection
        case "java/util/List": self = .list
        case "java/util/Set": self = .set
        case "java/util/ArrayList": self = .arrayList
        case "kotlin/ranges/IntRange": self = .intRange
        case "kotlin/ranges/IntProgression": self = .intProgression
        case nil: self = .unavailable
        default: self = .other
        }
    }
}

enum JVMCollectionAggregateProjection: UInt8 {
    case unavailable = 0
    case invariant = 1
    case out = 2
    case input = 3
    case star = 4
}

enum JVMCollectionAggregateElementKind: UInt8 {
    case byte = 1
    case short = 2
    case int = 3
    case long = 4
    case float = 5
    case double = 6
    case ubyte = 7
    case ushort = 8
    case uint = 9
    case ulong = 10
    case char = 11
    case boolean = 12

    init(_ primitive: PrimitiveType) {
        switch primitive {
        case .byte: self = .byte
        case .short: self = .short
        case .int: self = .int
        case .long: self = .long
        case .float: self = .float
        case .double: self = .double
        case .ubyte: self = .ubyte
        case .ushort: self = .ushort
        case .uint: self = .uint
        case .ulong: self = .ulong
        case .char: self = .char
        case .boolean: self = .boolean
        }
    }

    var jvmValueType: JVMValueType {
        switch self {
        case .byte: .byte
        case .short: .short
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .ubyte: .ubyte
        case .ushort: .ushort
        case .uint: .uint
        case .ulong: .ulong
        case .char: .char
        case .boolean: .boolean
        }
    }
}

enum JVMCollectionAggregateNumericType: UInt8 {
    case int = 1
    case long = 2
    case float = 3
    case double = 4
    case uint = 5
    case ulong = 6

    var jvmValueType: JVMValueType {
        switch self {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .uint: .uint
        case .ulong: .ulong
        }
    }
}

enum JVMCollectionAggregateNullability: UInt8 {
    case unknown = 0
    case nonNull = 1
    case nullable = 2
    case platform = 3

    init(_ nullability: Nullability) {
        self = Self(rawValue: nullability.transportOrdinal + 1) ?? .unknown
    }
}

enum JVMCollectionAggregateCallbackShape: UInt8 {
    case unavailable = 0
    case binary = 1
    case otherArity = 2
    case notFunction = 3

    init(_ signature: FunctionType?) {
        guard let signature else {
            self = .notFunction
            return
        }
        self = signature.params.count == 2 ? .binary : .otherArity
    }
}

enum JVMCollectionAggregateSelection: UInt8 {
    case none = 0
    case runningReduce = 1
    case numericAggregate = 2
}

enum JVMCollectionAggregateRejection: UInt8 {
    case none = 0
    case unsupportedOperation = 1
    case invalidArgumentCount = 2
    case spreadArgument = 3
    case unsupportedOwner = 4
    case extensionCall = 5
    case missingElementType = 6
    case rejectedProjection = 7
    case nullableElement = 8
    case nonPrimitiveElement = 9
    case unsupportedElementType = 10
}

struct JVMCollectionAggregateFacts: Equatable {
    var operation: JVMCollectionAggregateOperation
    var typeOwner: JVMCollectionAggregateOwner = .unavailable
    var expressionOwner: JVMCollectionAggregateOwner = .unavailable
    var argumentCount: Int = 0
    var firstArgumentIsSpread = false
    var isExtension = false
    var projection: JVMCollectionAggregateProjection = .unavailable
    var elementType: JVMCollectionAggregateElementKind?
    var elementNullability: JVMCollectionAggregateNullability = .unknown
    var primitiveNullability: JVMCollectionAggregateNullability = .unknown
    var callbackShape: JVMCollectionAggregateCallbackShape = .unavailable
}

struct JVMCollectionAggregatePlan: Equatable {
    let selection: JVMCollectionAggregateSelection
    let elementType: JVMCollectionAggregateElementKind?
    let accumulatorType: JVMCollectionAggregateNumericType?
    let usesCounter: Bool
    let emptyAverageIsNaN: Bool
    let rejection: JVMCollectionAggregateRejection
    let callbackRejected: Bool
}

enum LeanJVMCollectionAggregatePlanner {
    private static let scalarBinding: JVMCollectionAggregatePlanScalar? = {
        JVMCollectionAggregatePlanScalar(resolve: LeanParser.resolveFeatureSymbol)
    }()

    static func plan(_ facts: JVMCollectionAggregateFacts) -> JVMCollectionAggregatePlan? {
        guard let result = scalarBinding?.call(JVMCollectionAggregatePlanInput(
            operation: facts.operation.rawValue,
            typeOwner: facts.typeOwner.rawValue,
            expressionOwner: facts.expressionOwner.rawValue,
            argumentCount: UInt8(clamping: facts.argumentCount),
            firstArgumentIsSpread: facts.firstArgumentIsSpread ? 1 : 0,
            isExtension: facts.isExtension ? 1 : 0,
            projection: facts.projection.rawValue,
            elementType: facts.elementType?.rawValue ?? 0,
            elementNullability: facts.elementNullability.rawValue,
            primitiveNullability: facts.primitiveNullability.rawValue,
            callbackShape: facts.callbackShape.rawValue
        )) else { return nil }
        guard let selection = JVMCollectionAggregateSelection(rawValue: result.selection),
              let rejection = JVMCollectionAggregateRejection(rawValue: result.rejection),
              result.usesCounter <= 1,
              result.emptyAverageIsNaN <= 1,
              result.callbackRejected <= 1
        else { return nil }
        let elementType = result.elementType == 0
            ? nil
            : JVMCollectionAggregateElementKind(rawValue: result.elementType)
        let accumulatorType = result.accumulatorType == 0
            ? nil
            : JVMCollectionAggregateNumericType(rawValue: result.accumulatorType)
        guard result.elementType == 0 || elementType != nil,
              result.accumulatorType == 0 || accumulatorType != nil
        else { return nil }
        if selection == .numericAggregate {
            guard elementType != nil, accumulatorType != nil, rejection == .none else { return nil }
        }
        if selection == .none {
            guard rejection != .none else { return nil }
        }
        return JVMCollectionAggregatePlan(
            selection: selection,
            elementType: elementType,
            accumulatorType: accumulatorType,
            usesCounter: result.usesCounter == 1,
            emptyAverageIsNaN: result.emptyAverageIsNaN == 1,
            rejection: rejection,
            callbackRejected: result.callbackRejected == 1
        )
    }

    static func elementFacts(
        receiverType: TypeID,
        types: TypeSystem
    ) -> (projection: JVMCollectionAggregateProjection,
          elementType: JVMCollectionAggregateElementKind?,
          elementNullability: JVMCollectionAggregateNullability,
          primitiveNullability: JVMCollectionAggregateNullability) {
        guard case let .classType(receiverClass) = types.kind(of: receiverType),
              let argument = receiverClass.args.first
        else { return (.unavailable, nil, .unknown, .unknown) }

        let projection: JVMCollectionAggregateProjection
        let type: TypeID?
        switch argument {
        case let .invariant(projected):
            projection = .invariant
            type = projected
        case let .out(projected):
            projection = .out
            type = projected
        case .in:
            return (.input, nil, .unknown, .unknown)
        case .star:
            return (.star, nil, .unknown, .unknown)
        }
        guard let type else { return (projection, nil, .unknown, .unknown) }
        let declaredNullability = JVMCollectionAggregateNullability(types.nullability(of: type))
        guard case let .primitive(primitive, primitiveNullability) = types.kind(of: type) else {
            return (projection, nil, declaredNullability, .unknown)
        }
        return (
            projection,
            JVMCollectionAggregateElementKind(primitive),
            declaredNullability,
            JVMCollectionAggregateNullability(primitiveNullability)
        )
    }
}

extension LeanParser {
    enum JVMContextQuery: Equatable {
        case boundReceiver
        case local(Int)
        case implicit(Int)
    }

    enum JVMContextResolution<Value> {
        case found(Value)
        case missing
        case unavailable
    }

    private typealias ProbeJVMContext = @convention(c) (UnsafeMutableRawPointer, UInt8, Int) -> UInt8
    private typealias JVMContextResolutionEntry = @convention(c) (
        UnsafeMutableRawPointer, ProbeJVMContext, UInt8, Int, Int
    ) -> UInt64

    private static let jvmContextResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_context_resolution", as: JVMContextResolutionEntry.self
    )

    private final class JVMContextProbe {
        let matches: (JVMContextQuery) -> Bool

        init(matches: @escaping (JVMContextQuery) -> Bool) {
            self.matches = matches
        }
    }

    static func resolveJVMContextArgument<Value>(
        hasBoundSymbol: Bool,
        scopeCount: Int,
        implicitCount: Int,
        candidate: @escaping (JVMContextQuery) -> Value?
    ) -> JVMContextResolution<Value> {
        guard let resolve = jvmContextResolutionEntry else { return .unavailable }
        var matched: Value?
        let probe = JVMContextProbe { query in
            guard let value = candidate(query) else { return false }
            matched = value
            return true
        }
        let status = withExtendedLifetime(probe) {
            resolve(Unmanaged.passUnretained(probe).toOpaque(), { state, kind, index in
                let probe = Unmanaged<JVMContextProbe>.fromOpaque(state).takeUnretainedValue()
                let query: JVMContextQuery
                switch kind {
                case 0: query = .boundReceiver
                case 1: query = .local(index)
                case 2: query = .implicit(index)
                default: return 0
                }
                return probe.matches(query) ? 1 : 0
            }, hasBoundSymbol ? 1 : 0, scopeCount, implicitCount)
        }
        if status == 0 { return .missing }
        guard status == 1, let matched else { return .unavailable }
        return .found(matched)
    }
}

extension LeanParser {
    struct JVMEnumEntryInitialization: Equatable {
        let constructor: SymbolID
        let usesEntryClass: Bool
    }

    private typealias JVMEnumEntryPlan = @convention(c) (
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UnsafePointer<UInt64>?, Int
    ) -> UInt64
    private typealias JVMEnumEntryNeedsDefaultArguments = @convention(c) (UnsafePointer<UInt32>?, Int) -> UInt8

    private static let jvmEnumEntryPlan = featureSymbol(
        "kswiftk_lean_parser_jvm_enum_entry_plan", as: JVMEnumEntryPlan.self
    )
    private static let jvmEnumEntryNeedsDefaultArguments = featureSymbol(
        "kswiftk_lean_parser_jvm_enum_entry_needs_default_arguments", as: JVMEnumEntryNeedsDefaultArguments.self
    )

    static func planJVMEnumEntry(
        owner: SymbolID,
        name: InternedString,
        bodyOwner: SymbolID?,
        bodyName: InternedString?,
        bound: SymbolID?,
        primary: SymbolID?,
        declared: [SymbolID]
    ) -> JVMEnumEntryInitialization? {
        func wireID(_ rawValue: Int32?) -> UInt64 {
            rawValue.map { UInt64(UInt32(bitPattern: $0)) } ?? .max
        }

        let plan = requireLeanResult(jvmEnumEntryPlan)
        let constructors = declared.map { wireID($0.rawValue) }
        let word = constructors.withUnsafeBufferPointer { ids in
            plan(
                wireID(owner.rawValue), wireID(name.rawValue), wireID(bodyOwner?.rawValue),
                wireID(bodyName?.rawValue), wireID(bound?.rawValue), wireID(primary?.rawValue),
                ids.baseAddress, ids.count
            )
        }
        if word == .max { return nil }
        let constructor = requireLeanResult(UInt32(exactly: word >> 1))
        return JVMEnumEntryInitialization(
            constructor: SymbolID(rawValue: Int32(bitPattern: constructor)), usesEntryClass: word & 1 != 0
        )
    }

    static func needsJVMEnumEntryDefaultArguments(_ masks: [UInt32]) -> Bool {
        let plan = requireLeanResult(jvmEnumEntryNeedsDefaultArguments)
        let result = masks.withUnsafeBufferPointer { plan($0.baseAddress, $0.count) }
        return requireLeanResult(result <= 1 ? result == 1 : nil)
    }
}

extension LeanParser {
    private static let jvmExitedFinalizerIndicesEntry = featureSymbol(
        "kswiftk_lean_batch_jvm_exited_finalizer_indices", as: LeanBatchCall.EntryPoint.self
    )
    private static let jvmLiveFinalizerRegionsEntry = featureSymbol(
        "kswiftk_lean_batch_jvm_live_finalizer_regions", as: LeanBatchCall.EntryPoint.self
    )

    static func jvmExitedFinalizerIndices(loopDepths: [Int], leavingLoop: Int?, leavingInline: Int?) -> [Int] {
        let input = [leavingLoop.map(UInt64.init) ?? .max, leavingInline.map(UInt64.init) ?? .max]
            + loopDepths.map(UInt64.init)
        return requireLeanResult(try? LeanBatchCall.invoke(
            jvmExitedFinalizerIndicesEntry, input: input, outputCapacity: loopDepths.count
        ).get()).map(Int.init)
    }

    static func jvmLiveFinalizerRegions(regionDepth: Int, activeStarts: [Bool]) -> [Int] {
        let input = [UInt64(regionDepth)] + activeStarts.map { $0 ? 1 : 0 }
        return requireLeanResult(try? LeanBatchCall.invoke(
            jvmLiveFinalizerRegionsEntry, input: input, outputCapacity: activeStarts.count
        ).get()).map(Int.init)
    }
}

extension LeanParser {
    enum JVMImplicitReceiver: UInt8 {
        case contextual = 1
        case outer = 2
        case extensionValue = 3
        case thisValue = 4

        private static let ordinary = requireLeanResult(loadPlan(memberExtension: false))
        private static let member = requireLeanResult(loadPlan(memberExtension: true))

        static func resolve<Value>(
            memberExtension: Bool,
            lookup: (Self) -> Value?
        ) -> Value? {
            for source in memberExtension ? member : ordinary {
                if let value = lookup(source) { return value }
            }
            return nil
        }

        private static func loadPlan(memberExtension: Bool) -> [Self]? {
            typealias Entry = @convention(c) (UInt8) -> UInt32
            guard let entry = LeanParser.featureSymbol("kswiftk_lean_jvm_implicit_receiver_plan", as: Entry.self)
            else { return nil }

            // Candidate tags are packed in lookup order from the least significant byte.
            var packed = entry(memberExtension ? 1 : 0)
            guard packed != 0 else { return nil }
            var sources: [Self] = []
            while packed != 0 {
                guard let source = Self(rawValue: UInt8(truncatingIfNeeded: packed)) else { return nil }
                sources.append(source)
                packed >>= 8
            }
            return sources
        }
    }
}

extension LeanParser {
    private typealias JVMImportedContextArgumentsEntry = @convention(c) (
        UInt64, UInt64, UInt64, UInt64, UInt8, UInt8
    ) -> UInt8

    private static let jvmImportedContextArgumentsEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_imported_context_arguments", as: JVMImportedContextArgumentsEntry.self
    )

    enum JVMImportedContextArgumentMode: UInt8 {
        case invalid = 0
        case explicit = 1
        case implicit = 2
    }

    static func jvmImportedContextArgumentMode(
        contextCount: Int, sourceCount: Int, signatureContextCount: Int, signatureParameterCount: Int,
        hasReceiver: Bool, hasContextMapping: Bool
    ) -> JVMImportedContextArgumentMode? {
        guard let entry = jvmImportedContextArgumentsEntry else { return nil }
        return JVMImportedContextArgumentMode(rawValue: entry(
            UInt64(contextCount), UInt64(sourceCount), UInt64(signatureContextCount),
            UInt64(signatureParameterCount), hasReceiver ? 1 : 0, hasContextMapping ? 1 : 0
        ))
    }
}

extension LeanParser {
    struct JVMInlineArgumentParameterFacts: Equatable, Sendable {
        let isNoinline: Bool
        let isCrossinline: Bool
        let typeIsTypeParam: Bool
        let hasDefault: Bool
        let defaultIsLambdaLiteral: Bool
    }

    enum JVMInlineArgumentExpressionKind: UInt64, Equatable, Sendable {
        case other = 0
        case lambdaLiteral = 1
        case nameRef = 2
    }

    struct JVMInlineArgumentFacts: Equatable, Sendable {
        let mappedParameter: Int?
        let expressionKind: JVMInlineArgumentExpressionKind
        let isShadowed: Bool
        let hasForwardBinding: Bool
    }

    enum JVMInlineArgumentExplicitAction: Equatable, Sendable {
        case inlineLiteral
        case forwardedInlineLambda
        case ordinaryValue
    }

    enum JVMInlineArgumentDefaultAction: Equatable, Sendable {
        case inlineLiteral
        case ordinaryValue
    }

    struct JVMInlineArgumentExplicitStep: Equatable, Sendable {
        let sourceIndex: Int
        let parameterIndex: Int
        let action: JVMInlineArgumentExplicitAction
    }

    struct JVMInlineArgumentDefaultStep: Equatable, Sendable {
        let parameterIndex: Int
        let action: JVMInlineArgumentDefaultAction
    }

    struct JVMInlineArgumentPlan: Equatable, Sendable {
        let explicit: [JVMInlineArgumentExplicitStep]
        let defaults: [JVMInlineArgumentDefaultStep]
    }

    enum JVMInlineArgumentPlanError: Equatable, Sendable {
        case invalidArgumentMapping
        case duplicateArgumentMapping
        case missingDefaultExpression
    }

    enum JVMInlineArgumentPlanOutcome: Equatable, Sendable {
        case invalid(JVMInlineArgumentPlanError)
        case valid(JVMInlineArgumentPlan)
    }

    private static func inlineArgumentInputWords(
        parameters: [JVMInlineArgumentParameterFacts],
        arguments: [JVMInlineArgumentFacts]
    ) -> [UInt64] {
        var words = [UInt64(parameters.count), UInt64(arguments.count)]
        for parameter in parameters {
            var flags = UInt64(0)
            if parameter.isNoinline { flags |= 1 }
            if parameter.isCrossinline { flags |= 2 }
            if parameter.typeIsTypeParam { flags |= 4 }
            if parameter.hasDefault { flags |= 8 }
            if parameter.defaultIsLambdaLiteral { flags |= 16 }
            words.append(flags)
        }
        for argument in arguments {
            words.append(argument.mappedParameter == nil ? 0 : 1)
            if let mapped = argument.mappedParameter, mapped >= 0 {
                words.append(UInt64(mapped))
            } else {
                words.append(UInt64.max)
            }
            words.append(argument.expressionKind.rawValue)
            words.append(argument.isShadowed ? 1 : 0)
            words.append(argument.hasForwardBinding ? 1 : 0)
        }
        return words
    }

    private static func decodeInlineArgumentPlan(
        _ output: [UInt64],
        parameterCount: Int,
        argumentCount: Int
    ) -> JVMInlineArgumentPlanOutcome? {
        guard output.count >= 4 else { return nil }
        if output[0] == 0 {
            guard output.count == 4 else { return nil }
            switch output[1] {
            case 1: return .invalid(.invalidArgumentMapping)
            case 2: return .invalid(.duplicateArgumentMapping)
            case 3: return .invalid(.missingDefaultExpression)
            default: return nil
            }
        }
        guard output[0] == 1, output[1] == 0,
              let explicitCount = Int(exactly: output[2]),
              let defaultCount = Int(exactly: output[3]),
              explicitCount == argumentCount
        else { return nil }

        var offset = 4
        var explicit: [JVMInlineArgumentExplicitStep] = []
        explicit.reserveCapacity(explicitCount)
        for expectedSourceIndex in 0 ..< explicitCount {
            guard offset + 3 <= output.count else { return nil }
            let action: JVMInlineArgumentExplicitAction
            switch output[offset] {
            case 1: action = .inlineLiteral
            case 2: action = .forwardedInlineLambda
            case 3: action = .ordinaryValue
            default: return nil
            }
            guard let sourceIndex = Int(exactly: output[offset + 1]),
                  let parameterIndex = Int(exactly: output[offset + 2]),
                  sourceIndex == expectedSourceIndex,
                  parameterIndex >= 0, parameterIndex < parameterCount else { return nil }
            explicit.append(JVMInlineArgumentExplicitStep(sourceIndex: sourceIndex, parameterIndex: parameterIndex, action: action))
            offset += 3
        }

        var defaults: [JVMInlineArgumentDefaultStep] = []
        defaults.reserveCapacity(defaultCount)
        for _ in 0 ..< defaultCount {
            guard offset + 2 <= output.count else { return nil }
            let action: JVMInlineArgumentDefaultAction
            switch output[offset] {
            case 1: action = .inlineLiteral
            case 2: action = .ordinaryValue
            default: return nil
            }
            guard let parameterIndex = Int(exactly: output[offset + 1]),
                  parameterIndex >= 0, parameterIndex < parameterCount else { return nil }
            defaults.append(JVMInlineArgumentDefaultStep(parameterIndex: parameterIndex, action: action))
            offset += 2
        }
        guard offset == output.count else { return nil }

        let supplied = Set(explicit.map(\.parameterIndex))
        let expectedDefaults = (0 ..< parameterCount).filter { !supplied.contains($0) }
        guard supplied.count == explicit.count,
              defaults.map(\.parameterIndex) == expectedDefaults else { return nil }
        return .valid(JVMInlineArgumentPlan(explicit: explicit, defaults: defaults))
    }

    static func jvmInlineArgumentPlan(
        parameters: [JVMInlineArgumentParameterFacts],
        arguments: [JVMInlineArgumentFacts]
    ) -> JVMInlineArgumentPlanOutcome? {
        let input = inlineArgumentInputWords(parameters: parameters, arguments: arguments)
        guard let result = runScan(
            JVMInlineArgumentPlanInput(values: input),
            capacityBoost: 4 + arguments.count * 3 + parameters.count * 2
        ) else { return nil }
        return decodeInlineArgumentPlan(result.words, parameterCount: parameters.count, argumentCount: arguments.count)
    }
}

extension LeanParser {
    private typealias LoadMetadataType = @convention(c) (UnsafeMutableRawPointer, UInt64) -> UInt64
    private typealias ReadMetadataTypeChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias FinishMetadataType = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt8) -> UInt8
    private typealias ExpandMetadataType = @convention(c) (
        UInt64, Int, Int, UnsafeMutableRawPointer, LoadMetadataType, ReadMetadataTypeChild, FinishMetadataType
    ) -> Int32

    private static let expandMetadataTypeEntry = featureSymbol(
        "kswiftk_lean_parser_expand_jvm_metadata_type", as: ExpandMetadataType.self
    )

    private final class MetadataTypeCallbacks {
        let load: (UInt64) -> (nullable: Bool, children: [UInt64])?
        let finish: (UInt64, Bool) -> Bool
        var children: [UInt64] = []

        init(load: @escaping (UInt64) -> (nullable: Bool, children: [UInt64])?, finish: @escaping (UInt64, Bool) -> Bool) {
            self.load = load
            self.finish = finish
        }
    }

    static func expandJVMMetadataType(
        root: UInt64, tableSize: Int, firstNullable: Int,
        load: @escaping (UInt64) -> (nullable: Bool, children: [UInt64])?,
        finish: @escaping (UInt64, Bool) -> Bool
    ) -> Bool {
        guard let expand = expandMetadataTypeEntry else { return false }
        let callbacks = MetadataTypeCallbacks(load: load, finish: finish)
        return withExtendedLifetime(callbacks) {
            expand(root, tableSize, firstNullable, Unmanaged.passUnretained(callbacks).toOpaque(), { state, reference in
                let callbacks = Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue()
                guard let shape = callbacks.load(reference) else { return UInt64.max }
                callbacks.children = shape.children
                return (UInt64(shape.children.count) << 1) | (shape.nullable ? 1 : 0)
            }, { state, index in
                Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue().children[index]
            }, { state, reference, nullable in
                let callbacks = Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue()
                return callbacks.finish(reference, nullable != 0) ? 1 : 0
            }) == 1
        }
    }
}

extension LeanParser {
    struct JVMMetadataStringRecord {
        let count: Int
        let literal: ArraySlice<UInt8>?
        let predefined: Int?
        let substring: [Int]
        let replacement: [Int]
        let operation: Int
    }

    private typealias JVMMetadataStrings = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt64>?

    private static let jvmMetadataStringsEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_metadata_strings", as: JVMMetadataStrings.self
    )

    static func resolveJVMMetadataStrings(_ strings: [String], records: [JVMMetadataStringRecord]) -> [String]? {
        guard let resolve = jvmMetadataStringsEntry else {
            preconditionFailure("Lean JVM metadata string resolution is unavailable")
        }

        func optionalWord(_ value: Int?) -> UInt64 {
            value.map { UInt64($0) + 1 } ?? 0
        }

        var input = [UInt64(strings.count), UInt64(records.count)]
        for string in strings {
            let units = string.utf16
            input.append(UInt64(units.count))
            input.append(contentsOf: units.lazy.map(UInt64.init))
        }
        for record in records {
            input.append(contentsOf: [
                UInt64(record.count),
                optionalWord(record.predefined),
                UInt64(record.operation),
                optionalWord(record.substring.first),
                optionalWord(record.substring.dropFirst().first),
                optionalWord(record.replacement.first),
                optionalWord(record.replacement.dropFirst().first),
                optionalWord(record.literal?.count),
            ])
            if let literal = record.literal {
                input.append(contentsOf: literal.lazy.map(UInt64.init))
            }
        }

        var written = 0
        guard let pointer = input.withUnsafeBufferPointer({ resolve($0.baseAddress, $0.count, &written) }) else {
            return nil
        }
        defer { free(pointer) }
        var output = UnsafeBufferPointer(start: pointer, count: written)[...]
        var names: [String] = []
        names.reserveCapacity(strings.count)
        for _ in strings {
            guard let replace = output.popFirst(), replace <= 1,
                  let length = output.popFirst(), length <= output.count
            else { return nil }
            let units = output.prefix(Int(length))
            let name = String(decoding: units.lazy.map(UInt16.init), as: UTF16.self)
            // Foundation preserves a dollar sign when it is part of a larger grapheme.
            names.append(replace == 1 ? name.replacingOccurrences(of: "$", with: ".") : name)
            output = output.dropFirst(Int(length))
        }
        return output.isEmpty ? names : nil
    }
}

extension LeanParser {
    private static let jvmNullableFloatingEqualityScalarBinding: JVMNullableFloatingEqualityScalar? = {
        JVMNullableFloatingEqualityScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmNullableFloatingEquality(
        operatorCode: UInt8,
        leftShape: UInt8,
        rightShape: UInt8
    ) -> JVMNullableFloatingEqualityResult? {
        jvmNullableFloatingEqualityScalarBinding?.call(JVMNullableFloatingEqualityInput(
            operatorCode: operatorCode,
            leftShape: leftShape,
            rightShape: rightShape
        ))
    }
}

extension LeanParser {
    private static let jvmRangeStepPlanScalarBinding: JVMRangeStepPlanScalar? = {
        JVMRangeStepPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmRangeStepPlan(_ input: JVMRangeStepPlanInput) -> UInt8? {
        jvmRangeStepPlanScalarBinding?.call(input)?.planCode
    }
}

extension LeanParser {
    enum JVMReifiedTypeShape: UInt8 {
        case concrete = 0
        case plainParameter = 1
        case reifiedParameter = 2
        case arrayWithoutArgument = 3
        case invariantArray = 4
        case outArray = 5
        case inArray = 6
        case starArray = 7
    }

    enum JVMReifiedTypeStep: UInt8 {
        case reject = 0
        case accept = 1
        case useParameter = 2
        case visitElement = 3
    }

    private static let jvmReifiedTypeBinding = JVMReifiedTypeScalar(resolve: resolveFeatureSymbol)

    static func jvmReifiedTypeStep(for shape: JVMReifiedTypeShape) -> JVMReifiedTypeStep {
        let result = jvmReifiedTypeBinding?.call(JVMReifiedTypeInput(shape: shape.rawValue))
        return requireLeanResult(result.flatMap { JVMReifiedTypeStep(rawValue: $0.step) })
    }
}

extension LeanParser {
    /// Runs the generated typed scan binding for JVM sequence-builder name
    /// resolution. The two-word result is `(status, interned name bits)`.
    static func jvmSequenceBuilderResolution(
        words: [UInt64],
        requiresResolvedLibraryCalls: Bool,
        hasName: Bool,
        localShadowed: Bool,
        kotlin: UInt64,
        sequences: UInt64,
        sequenceName: UInt64,
        iteratorName: UInt64
    ) -> JVMSequenceBuilderResolutionResult? {
        runScan(JVMSequenceBuilderResolutionInput(
            words: words,
            requiresResolvedLibraryCalls: requiresResolvedLibraryCalls,
            hasName: hasName,
            localShadowed: localShadowed,
            kotlin: kotlin,
            sequences: sequences,
            sequenceName: sequenceName,
            iteratorName: iteratorName
        ))
    }
}

extension LeanParser {
    /// Runs the typed String.format scan. Four output words per vararg flag
    /// plus the fixed response header cover the largest legal evaluation plan.
    static func jvmStringFormat(_ input: JVMStringFormatInput) -> JVMStringFormatResult? {
        runScan(input, capacityBoost: input.spreadFlags.count * 4 + 8)
    }
}

// MARK: - JVMDataClassPropertyPlan

extension LeanParser {
    enum JVMDataClassEquality: UInt8 {
        case ordinary = 0
        case floatingCompare = 1
    }

    enum JVMDataClassHashing: UInt8 {
        case object = 0
        case objectArray = 1
        case primitiveArray = 2
        case primitiveWrapper = 3
        case unsignedWrapper = 4
    }

    static func jvmDataClassPropertyPlan(_ type: JVMValueType) -> (equality: JVMDataClassEquality, hashing: JVMDataClassHashing) {
        var descriptor = type.descriptor.utf8.makeIterator()
        let input = JVMDataClassPropertyPlanInput(
            descriptorHead: descriptor.next() ?? 0,
            descriptorNext: descriptor.next() ?? 0,
            isUnsigned: type.unsignedName == nil ? 0 : 1
        )
        let result = requireLeanResult(bindings?.scalars.jVMDataClassPropertyPlan.call(input))
        return (
            equality: requireLeanResult(JVMDataClassEquality(rawValue: result.equality)),
            hashing: requireLeanResult(JVMDataClassHashing(rawValue: result.hashing))
        )
    }
}

// MARK: - JVMInlineBodyDeferral

extension LeanParser {
    static func canScanDeferredJVMInlineBody(
        for function: FunDecl, hasDirectAssignment: Bool
    ) -> Bool {
        let input = JVMInlineBodyHeaderInput(
            isInline: function.isInline ? 1 : 0,
            hasAnnotations: function.annotations.isEmpty ? 0 : 1,
            hasContextReceivers: function.contextReceivers.isEmpty ? 0 : 1,
            hasDefaultArgument: function.valueParams.contains { $0.defaultValue != nil } ? 1 : 0,
            hasDirectAssignment: hasDirectAssignment ? 1 : 0
        )
        return requireLeanResult(bindings?.scalars.jVMInlineBodyHeader.call(input)).eligible == 1
    }

    static func canDeferJVMInlineBody(
        _ groups: [(raw: [Token], filtered: [Token])], interner: StringInterner
    ) -> Bool {
        let input = JVMInlineBodyDeferralInput(
            tokenKinds: groups.flatMap { group in
                group.raw.lazy.map { jvmInlineBodyTokenKind($0.kind, interner: interner) }
            },
            statementGroupCount: UInt64(groups.count)
        )
        return requireLeanResult(runScan(input)).eligible
    }

    private static func jvmInlineBodyTokenKind(_ kind: TokenKind, interner: StringInterner) -> UInt8 {
        switch kind {
        case .keyword(.class): 1
        case .keyword(.interface): 2
        case .keyword(.object): 3
        case .keyword(.typealias): 4
        case .keyword(.super): 5
        case let .identifier(name), let .backtickedIdentifier(name):
            interner.resolve(name) == "contract" ? 6 : 7
        default: 0
        }
    }
}

// MARK: - JVMInterfaceDefaultForwarders

extension LeanParser {
    struct InterfaceDefaultCandidate {
        let origin: SymbolID
        let declaration: SymbolID?
        let isSource: Bool
        let isAbstract: Bool
        let isShadowed: Bool
        let hasLegacyDefault: Bool
    }

    struct InterfaceDefaultGroup {
        let hasInheritedClassMethod: Bool
        let existingPrivate: [Bool]
        let candidates: [InterfaceDefaultCandidate]
    }

    enum InterfaceDefaultDispatch: UInt64 {
        case source = 1
        case foreignSpecial
        case foreignLegacy
    }

    static func mostSpecificInterfaceDefaults(
        _ interfaces: [SymbolID],
        isSubtype: (SymbolID, SymbolID) -> Bool
    ) -> [SymbolID]? {
        let strictSubtypes: [UInt64] = interfaces.flatMap { other in
            interfaces.map { candidate in other != candidate && isSubtype(other, candidate) ? 1 : 0 }
        }
        guard let result = runScan(JVMInterfaceDefaultRootsInput(strictSubtypes: strictSubtypes, count: UInt64(interfaces.count))),
              result.indices.allSatisfy({ $0 < UInt64(interfaces.count) })
        else { return nil }
        return result.indices.map { interfaces[Int($0)] }
    }

    static func interfaceDefaultForwarderSelections(
        _ groups: [InterfaceDefaultGroup],
        strictAncestors: (SymbolID) -> Set<SymbolID>
    ) -> [(index: Int, dispatch: InterfaceDefaultDispatch)?]? {
        func declarationID(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
        }
        let declarations = Set(groups.lazy.filter { $0.candidates.count > 1 }
            .flatMap(\.candidates).compactMap(\.declaration))
        var rows: [UInt64] = []
        for child in declarations {
            for parent in strictAncestors(child).intersection(declarations) {
                rows.append(declarationID(child))
                rows.append(declarationID(parent))
            }
        }
        let declarationEdgeCount = UInt64(rows.count / 2)
        for group in groups {
            rows.append(group.hasInheritedClassMethod ? 1 : 0)
            rows.append(UInt64(group.existingPrivate.count))
            rows.append(UInt64(group.candidates.count))
            rows.append(contentsOf: group.existingPrivate.map { $0 ? 1 : 0 })
            for candidate in group.candidates {
                rows.append(UInt64(UInt32(bitPattern: candidate.origin.rawValue)))
                rows.append(candidate.declaration.map(declarationID) ?? 0)
                rows.append(candidate.isSource ? 1 : 0)
                rows.append(candidate.isAbstract ? 1 : 0)
                rows.append(candidate.isShadowed ? 1 : 0)
                rows.append(candidate.hasLegacyDefault ? 1 : 0)
            }
        }
        let input = JVMInterfaceDefaultForwardersInput(
            rows: rows, groupCount: UInt64(groups.count), declarationEdgeCount: declarationEdgeCount
        )
        guard let result = runScan(input),
              result.valid, result.selections.count == groups.count * 2
        else { return nil }
        var selections: [(index: Int, dispatch: InterfaceDefaultDispatch)?] = []
        for (groupIndex, group) in groups.enumerated() {
            let candidateIndex = result.selections[groupIndex * 2]
            let dispatchCode = result.selections[groupIndex * 2 + 1]
            if dispatchCode == 0 {
                selections.append(nil)
            } else {
                guard candidateIndex < UInt64(group.candidates.count),
                      let dispatch = InterfaceDefaultDispatch(rawValue: dispatchCode)
                else { return nil }
                selections.append((Int(candidateIndex), dispatch))
            }
        }
        return selections
    }
}

// MARK: - JVMLoweredConstructor

extension LeanParser {
    static func loweredConstructorVisibility(flags: Int32) throws -> String? {
        guard let result = bindings?.scalars.jVMLoweredConstructorVisibility.call(
            JVMLoweredConstructorVisibilityInput(flags: UInt32(bitPattern: flags))
        ) else { throw JVMFrontendError(message: "Unable to classify Kotlin constructor visibility in Lean.") }
        switch result.isProtected {
        case nil: return nil
        case false: return ""
        case true: return "protected "
        }
    }

    static func loweredConstructorPlan(
        descriptor: String, parameterFlags: [UInt8], resolvedParameterCount: Int
    ) throws -> (descriptor: String, defaults: [Bool])? {
        var bytes = parameterFlags
        bytes.append(contentsOf: descriptor.utf8)
        let input = JVMLoweredConstructorInput(
            flagsAndDescriptor: bytes, parameterCount: UInt64(parameterFlags.count),
            resolvedParameterCount: UInt64(resolvedParameterCount)
        )
        guard let result = runScan(input, capacityBoost: parameterFlags.count) else {
            throw JVMFrontendError(message: "Unable to plan Kotlin constructor import in Lean.")
        }
        guard result.eligible else { return nil }
        guard result.defaults.count == parameterFlags.count,
              result.descriptorPrefix <= UInt64(descriptor.utf8.count) else {
            throw JVMFrontendError(message: "Invalid Kotlin constructor plan from Lean.")
        }
        let importedDescriptor = result.stripMarker
            ? String(decoding: descriptor.utf8.prefix(Int(result.descriptorPrefix)), as: UTF8.self) + ")V"
            : descriptor
        return (importedDescriptor, result.defaults.map { $0 != 0 })
    }
}

// MARK: - JvmStaticLowering

extension LeanParser {
    private static let jvmStaticWrapperLayoutBinding = JvmStaticWrapperLayoutScalar(resolve: resolveFeatureSymbol)
    private static let jvmStaticCallPlanBinding = JvmStaticCallPlanScalar(resolve: resolveFeatureSymbol)

    static func jvmStaticWrapperLayout(
        parameterCount: Int,
        valueParameterCount: Int,
        returnsUnit: Bool
    ) -> JvmStaticWrapperLayoutResult {
        guard let layout = jvmStaticWrapperLayoutBinding?.call(JvmStaticWrapperLayoutInput(
            parameterCount: UInt64(parameterCount),
            valueParameterCount: UInt64(valueParameterCount),
            returnsUnit: returnsUnit ? 1 : 0
        )) else {
            preconditionFailure("Lean @JvmStatic wrapper layout is unavailable")
        }
        return layout
    }

    static func jvmStaticCallPlan(
        isVirtual: Bool,
        dropsReceiver: Bool,
        hasArguments: Bool,
        canThrow: Bool,
        hasThrownResult: Bool,
        isSuperCall: Bool,
        hasQualifiedSuperType: Bool
    ) -> JvmStaticCallPlanResult {
        guard let plan = jvmStaticCallPlanBinding?.call(JvmStaticCallPlanInput(
            isVirtual: isVirtual ? 1 : 0,
            dropsReceiver: dropsReceiver ? 1 : 0,
            hasArguments: hasArguments ? 1 : 0,
            canThrow: canThrow ? 1 : 0,
            hasThrownResult: hasThrownResult ? 1 : 0,
            isSuperCall: isSuperCall ? 1 : 0,
            hasQualifiedSuperType: hasQualifiedSuperType ? 1 : 0
        )) else {
            preconditionFailure("Lean @JvmStatic call plan is unavailable")
        }
        return plan
    }
}
