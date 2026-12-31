// Structural classfile declaration carriers shared by program construction,
// metadata and emission. No dependency on AST/Sema or CompilerCore.

public struct JVMFieldKey: Hashable {
    public let name: String
    public let descriptor: String

    public init(name: String, descriptor: String) {
        self.name = name; self.descriptor = descriptor
    }
}

public struct JVMField {
    public let owner: String
    public let name: String
    public let type: JVMValueType
    public let access: UInt16
    public var annotations: [JVMAnnotation] = []
    public var isDeprecated = false
    public var constantValue: JVMConstant? = nil
    public var key: JVMFieldKey { JVMFieldKey(name: name, descriptor: type.descriptor) }

    package init(owner: String, name: String, type: JVMValueType, access: UInt16,
                 annotations: [JVMAnnotation] = [], isDeprecated: Bool = false,
                 constantValue: JVMConstant? = nil) {
        self.owner = owner
        self.name = name
        self.type = type
        self.access = access
        self.annotations = annotations
        self.isDeprecated = isDeprecated
        self.constantValue = constantValue
    }
}

public struct JVMRecordComponent {
    public let name: String
    public let type: JVMValueType
    public let genericSignature: String?

    public init(name: String, type: JVMValueType, genericSignature: String? = nil) {
        self.name = name
        self.type = type
        self.genericSignature = genericSignature
    }
}

public struct JVMEnclosingMethod {
    public let owner: String
    public let name: String
    public let descriptor: String

    public init(owner: String, name: String, descriptor: String) {
        self.owner = owner
        self.name = name
        self.descriptor = descriptor
    }
}

public struct JVMMethodParameter {
    public let name: String
    public let access: UInt16

    package init(_ name: String, access: UInt16 = 0) {
        self.name = name
        self.access = access
    }
}

public struct JVMForeignMethod: Sendable {
    public private(set) var owner: String
    public let name: String
    public let descriptor: String
    public let parameters: [JVMValueType]
    public let result: JVMValueType
    public let isStatic: Bool
    public let isInterface: Bool
    public let isAbstract: Bool
    public var isFinal: Bool = false
    public var isSpecial: Bool = false
    public var takesReceiverAsArgument = false
    package var isAccessorlessField = false
    public var isVarargs = false
    public var isSuspend = false
    public var isProtected = false
    package var isPackagePrivate = false
    package var isSynthetic = false
    /// An explicitly authored Kotlin declaration in the JDK source profile
    /// retains its logical signature when the physical Java method is bound.
    package var preservesAuthoredSignature = false
    /// Physical classfile authority for subclass constructor delegation; never inferred from source projection.
    package var isSubclassAccessibleConstructor = false
    public var annotations: [JVMAnnotation] = []
    public var annotationDefault: JVMAnnotationValue? = nil
    package var parameterAnnotations: [[JVMAnnotation]] = []
    package var kotlinSuspendFunction: JVMKotlinSuspendFunction?
    package var genericResultParameter: (name: String, classParameterIndices: Set<Int>)?
    package var genericSignature: String?
    package var kotlinOwnerResultParameter: String?
    package var kotlinConstructorParameterNames: [String]?
    package var kotlinConstructorParameterSourceTypes: [String]?
    package var kotlinCollisionSourceName: String?
    package var kotlinFunction: JVMKotlinFunction?
    /// Set when the classfile body calls `reifiedOperationMarker`: it cannot run
    /// directly and needs a per-call-site clone with the markers resolved.
    public var reifiedBody: JVMReifiedBody?
    public var isConstructor: Bool { name == "<init>" }

    package var sourceName: String { kotlinFunction?.name ?? kotlinSuspendFunction?.name ?? kotlinCollisionSourceName ?? name }

    package static func constructor(of owner: String, parameters: [JVMValueType] = []) -> JVMForeignMethod {
        JVMForeignMethod(owner: owner, name: "<init>", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V",
                         parameters: parameters, result: .reference(owner, nullable: false), isStatic: false,
                         isInterface: false, isAbstract: false)
    }

    package func withOwner(_ owner: String) -> JVMForeignMethod {
        var method = self
        method.owner = owner
        return method
    }

    package init(
        owner: String, name: String, descriptor: String, parameters: [JVMValueType], result: JVMValueType,
        isStatic: Bool, isInterface: Bool, isAbstract: Bool, isFinal: Bool = false, isSpecial: Bool = false,
        takesReceiverAsArgument: Bool = false, isAccessorlessField: Bool = false, isVarargs: Bool = false,
        isSuspend: Bool = false, isProtected: Bool = false, isPackagePrivate: Bool = false,
        isSynthetic: Bool = false, isSubclassAccessibleConstructor: Bool = false,
        annotations: [JVMAnnotation] = [], annotationDefault: JVMAnnotationValue? = nil,
        parameterAnnotations: [[JVMAnnotation]] = [], kotlinSuspendFunction: JVMKotlinSuspendFunction? = nil,
        genericResultParameter: (name: String, classParameterIndices: Set<Int>)? = nil,
        genericSignature: String? = nil, kotlinOwnerResultParameter: String? = nil,
        kotlinConstructorParameterNames: [String]? = nil, kotlinConstructorParameterSourceTypes: [String]? = nil,
        kotlinCollisionSourceName: String? = nil, kotlinFunction: JVMKotlinFunction? = nil,
        reifiedBody: JVMReifiedBody? = nil
    ) {
        self.owner = owner
        self.name = name
        self.descriptor = descriptor
        self.parameters = parameters
        self.result = result
        self.isStatic = isStatic
        self.isInterface = isInterface
        self.isAbstract = isAbstract
        self.isFinal = isFinal
        self.isSpecial = isSpecial
        self.takesReceiverAsArgument = takesReceiverAsArgument
        self.isAccessorlessField = isAccessorlessField
        self.isVarargs = isVarargs
        self.isSuspend = isSuspend
        self.isProtected = isProtected
        self.isPackagePrivate = isPackagePrivate
        self.isSynthetic = isSynthetic
        self.isSubclassAccessibleConstructor = isSubclassAccessibleConstructor
        self.annotations = annotations
        self.annotationDefault = annotationDefault
        self.parameterAnnotations = parameterAnnotations
        self.kotlinSuspendFunction = kotlinSuspendFunction
        self.genericResultParameter = genericResultParameter
        self.genericSignature = genericSignature
        self.kotlinOwnerResultParameter = kotlinOwnerResultParameter
        self.kotlinConstructorParameterNames = kotlinConstructorParameterNames
        self.kotlinConstructorParameterSourceTypes = kotlinConstructorParameterSourceTypes
        self.kotlinCollisionSourceName = kotlinCollisionSourceName
        self.kotlinFunction = kotlinFunction
        self.reifiedBody = reifiedBody
    }
}
