public enum StdlibSurfaceOwnerKind: String, CaseIterable, Equatable, Hashable, Sendable {
    case list
    case set
    case map
    case sequence
}

public struct StdlibSurfaceArity: Equatable, Hashable, Sendable {
    public let minimum: Int
    public let maximum: Int

    public init(_ range: ClosedRange<Int>) {
        self.minimum = range.lowerBound
        self.maximum = range.upperBound
    }

    public func accepts(_ count: Int) -> Bool {
        count >= minimum && count <= maximum
    }
}

public enum StdlibSurfaceReturnStrategy: String, Equatable, Hashable, Sendable {
    case any
    case nullableAny
    case receiver
    case receiverElement
    case nullableReceiverElement
    case unit
    case boolean
    case int
    case sequence
}

public enum StdlibSurfaceLambdaReturnStrategy: String, Equatable, Hashable, Sendable {
    case boolean
    case unit
}

public enum StdlibSurfaceLambdaExpectation: Equatable, Hashable, Sendable {
    case none
    case receiverElement(argumentIndex: Int, returnStrategy: StdlibSurfaceLambdaReturnStrategy)
}

public struct StdlibSurfaceSpec: Equatable, Hashable, Sendable {
    public let ownerKind: StdlibSurfaceOwnerKind
    public let memberName: String
    public let arity: StdlibSurfaceArity
    public let runtimeLinkName: String
    public let returnStrategy: StdlibSurfaceReturnStrategy
    public let lambdaExpectation: StdlibSurfaceLambdaExpectation

    public static let collectionHOFMembers: [StdlibSurfaceSpec] =
        listHOFMembers + setHOFMembers + mapHOFMembers + sequenceHOFMembers

    public static func collectionHOFSpecs(
        ownerKind: StdlibSurfaceOwnerKind,
        memberName: String
    ) -> [StdlibSurfaceSpec] {
        collectionHOFMembers.filter {
            $0.ownerKind == ownerKind && $0.memberName == memberName
        }
    }

    public static func collectionHOFMember(
        ownerKind: StdlibSurfaceOwnerKind,
        memberName: String,
        arity: Int
    ) -> StdlibSurfaceSpec? {
        collectionHOFSpecs(ownerKind: ownerKind, memberName: memberName)
            .first { $0.arity.accepts(arity) }
    }

    public static func collectionHOFRuntimeLinkName(
        ownerKind: StdlibSurfaceOwnerKind,
        memberName: String,
        arity: Int,
        fallback: String
    ) -> String {
        collectionHOFMember(ownerKind: ownerKind, memberName: memberName, arity: arity)?.runtimeLinkName ?? fallback
    }
}
