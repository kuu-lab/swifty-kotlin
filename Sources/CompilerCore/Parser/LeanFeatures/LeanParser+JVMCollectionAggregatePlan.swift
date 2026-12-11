import Foundation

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
        switch nullability {
        case .nonNull: self = .nonNull
        case .nullable: self = .nullable
        case .platformType: self = .platform
        }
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
