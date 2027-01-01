// Neutral Kotlin class metadata records. The annotation/protobuf decoder
// and classpath binding policy remain in CompilerCore.

package struct JVMKotlinClassMetadata {
    package let classFlags: Int
    package let companion: String?
    package let typeParameters: [JVMTypeParameter]
    package let functions: [JVMKotlinFunctionInfo]
    /// Physical names point to the original ordered metadata records.
    package let functionIndicesByJVMName: [String: [Int]]
    package let properties: [JVMKotlinPropertyInfo]
    package let typeAliases: [JVMKotlinTypeAliasInfo]
    package let isPackage: Bool

    package init(classFlags: Int, companion: String?, typeParameters: [JVMTypeParameter],
         functions: [JVMKotlinFunctionInfo], properties: [JVMKotlinPropertyInfo],
         typeAliases: [JVMKotlinTypeAliasInfo], isPackage: Bool) {
        self.classFlags = classFlags
        self.companion = companion
        self.typeParameters = typeParameters
        self.functions = functions
        self.functionIndicesByJVMName = Dictionary(grouping: functions.indices) { functions[$0].jvmName }
        self.properties = properties
        self.typeAliases = typeAliases
        self.isPackage = isPackage
    }

    private var classKind: Int { (classFlags >> 6) & 7 }
    package var isCompanion: Bool { classKind == 6 }
}

package struct JVMKotlinFunctionInfo {
    package let name: String
    package let jvmName: String
    package let descriptor: String?
    package let flags: Int
    package let typeParameters: [JVMTypeParameter]
    package let receiver: JVMKotlinType?
    package let parameters: [JVMKotlinParameterInfo]
    package let result: JVMKotlinType

    package init(
        name: String,
        jvmName: String,
        descriptor: String?,
        flags: Int,
        typeParameters: [JVMTypeParameter],
        receiver: JVMKotlinType?,
        parameters: [JVMKotlinParameterInfo],
        result: JVMKotlinType
    ) {
        self.name = name
        self.jvmName = jvmName
        self.descriptor = descriptor
        self.flags = flags
        self.typeParameters = typeParameters
        self.receiver = receiver
        self.parameters = parameters
        self.result = result
    }

    package var isPublic: Bool { (flags >> 1) & 7 == 3 }
    package var isProtected: Bool { (flags >> 1) & 7 == 2 }
    package var isAbstract: Bool { (flags >> 4) & 3 == 2 }
    package var isOperator: Bool { flags & 256 != 0 }
    package var isInfix: Bool { flags & 512 != 0 }
    package var isSuspend: Bool { flags & 8192 != 0 }
}

package struct JVMKotlinParameterInfo {
    package let name: String
    package let type: JVMKotlinType
    package let varargType: JVMKotlinType?
    package let hasDefault: Bool

    package init(
        name: String,
        type: JVMKotlinType,
        varargType: JVMKotlinType?,
        hasDefault: Bool
    ) {
        self.name = name
        self.type = type
        self.varargType = varargType
        self.hasDefault = hasDefault
    }

}

package struct JVMKotlinPropertyInfo {
    package let flags: Int
    package let getter: String?
    package let getterDescriptor: String?
    package let setter: String?

    package init(
        flags: Int,
        getter: String?,
        getterDescriptor: String? = nil,
        setter: String?
    ) {
        self.flags = flags
        self.getter = getter
        self.getterDescriptor = getterDescriptor
        self.setter = setter
    }

    package var isAbstract: Bool { (flags >> 4) & 3 == 2 }
}

package struct JVMKotlinTypeAliasInfo {
    package let name: String
    package let typeParameters: [JVMTypeParameter]
    package let underlyingType: JVMKotlinType?
    package let expandedType: JVMKotlinType?
    package let isPublic: Bool
    package let isProtected: Bool

    package init(
        name: String,
        typeParameters: [JVMTypeParameter],
        underlyingType: JVMKotlinType?,
        expandedType: JVMKotlinType?,
        isPublic: Bool,
        isProtected: Bool
    ) {
        self.name = name
        self.typeParameters = typeParameters
        self.underlyingType = underlyingType
        self.expandedType = expandedType
        self.isPublic = isPublic
        self.isProtected = isProtected
    }

}
