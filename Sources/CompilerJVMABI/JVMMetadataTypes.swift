// Neutral JVM constants, annotations and Kotlin type metadata shared by
// classfile decoding and bytecode emission. No CompilerCore dependency.

public enum JVMConstant: Sendable {
    case int(Int32), long(Int64), float(Float), double(Double), boolean(Bool), string(String)
    case null
}

public indirect enum JVMKotlinType {
    case named(String, [JVMKotlinTypeArgument], nullable: Bool)
    case parameter(Int, nullable: Bool, definitelyNotNull: Bool)
    case flexible(JVMKotlinType, JVMKotlinType)
    case function([JVMKotlinType], JVMKotlinType, receiver: JVMKotlinType?, nullable: Bool, isSuspend: Bool = false, context: [JVMKotlinType] = [], isComposable: Bool = false)

    /// The physical callback carrier is determined by the root type, not
    /// by function arguments nested inside an ordinary generic nominal.
    /// Flexible types are represented by the same lower bound as projection.
    package var isRootFunctionType: Bool {
        switch self {
        case .function: true
        case .flexible(let lower, _): lower.isRootFunctionType
        case .named, .parameter: false
        }
    }
}
public struct JVMKotlinTypeArgument {
    public let type: JVMKotlinType?
    public let variance: Int
    public init(type: JVMKotlinType?, variance: Int) { self.type = type; self.variance = variance }
}
public struct JVMTypeParameter {
    public let id: Int
    public let name: String
    public let variance: Int
    public let bounds: [JVMKotlinType]
    public let signature: String
    public var annotations: [JVMAnnotation] = []
    public var isReified = false

    package init(id: Int, name: String, variance: Int, bounds: [JVMKotlinType], signature: String,
                 annotations: [JVMAnnotation] = [], isReified: Bool = false) {
        self.id = id
        self.name = name
        self.variance = variance
        self.bounds = bounds
        self.signature = signature
        self.annotations = annotations
        self.isReified = isReified
    }
}

public struct JVMAnnotation: Sendable {
    public let descriptor: String
    public var values: [(String, JVMAnnotationValue)]
    public var visible: Bool = true
    public init(descriptor: String, values: [(String, JVMAnnotationValue)] = [], visible: Bool = true) {
        self.descriptor = descriptor; self.values = values; self.visible = visible
    }
}
public indirect enum JVMAnnotationValue: Sendable {
    case constant(JVMConstant)
    case integral(Int32, UInt8)
    case enumEntry(String, String)
    case classType(String)
    case array([JVMAnnotationValue])
    case annotation(JVMAnnotation)
}
