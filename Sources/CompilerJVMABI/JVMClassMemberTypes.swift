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
