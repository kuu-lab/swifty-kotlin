// Neutral decoded JVM property metadata. The protobuf decoder and
// classfile getter/field binding policy remain in the reader/driver.

package struct JVMKotlinClassProperty {
    package let name: String
    package let hasExtensionReceiver: Bool
    package let getterName: String
    package let getterDescriptor: String
    package let hasGetterSignature: Bool
    package let annotationsMethodName: String?
    package let annotationsMethodDescriptor: String?
    package let fieldName: String?
    package let fieldDescriptor: String?
    package let isNullable: Bool
    package let isVar: Bool
    package let setterName: String?
    package let setterDescriptor: String?
    package let isSourceVisible: Bool
    package let isProtected: Bool
    package let sourceType: String?
    package let isMovedFromInterfaceCompanion: Bool

    package init(
        name: String,
        hasExtensionReceiver: Bool,
        getterName: String,
        getterDescriptor: String,
        hasGetterSignature: Bool,
        annotationsMethodName: String?,
        annotationsMethodDescriptor: String?,
        fieldName: String?,
        fieldDescriptor: String?,
        isNullable: Bool,
        isVar: Bool,
        setterName: String?,
        setterDescriptor: String?,
        isSourceVisible: Bool,
        isProtected: Bool,
        sourceType: String?,
        isMovedFromInterfaceCompanion: Bool
    ) {
        self.name = name
        self.hasExtensionReceiver = hasExtensionReceiver
        self.getterName = getterName
        self.getterDescriptor = getterDescriptor
        self.hasGetterSignature = hasGetterSignature
        self.annotationsMethodName = annotationsMethodName
        self.annotationsMethodDescriptor = annotationsMethodDescriptor
        self.fieldName = fieldName
        self.fieldDescriptor = fieldDescriptor
        self.isNullable = isNullable
        self.isVar = isVar
        self.setterName = setterName
        self.setterDescriptor = setterDescriptor
        self.isSourceVisible = isSourceVisible
        self.isProtected = isProtected
        self.sourceType = sourceType
        self.isMovedFromInterfaceCompanion = isMovedFromInterfaceCompanion
    }
}

package struct JVMKotlinFieldProperty {
    package let name: String
    package let isVar: Bool
    package let isSourceVisible: Bool
    package let isProtected: Bool
    package let sourceType: String?

    package init(
        name: String,
        isVar: Bool,
        isSourceVisible: Bool,
        isProtected: Bool,
        sourceType: String?
    ) {
        self.name = name
        self.isVar = isVar
        self.isSourceVisible = isSourceVisible
        self.isProtected = isProtected
        self.sourceType = sourceType
    }
}
