// Neutral raw JVM classfile inventory. The classfile reader, decoding,
// source projection and driver state remain in CompilerCore.

package struct JVMClassInfo: @unchecked Sendable {
    package let name: String
    package let flags: UInt16
    package var superclass: String?
    package let interfaces: [String]
    package var methods: [JVMForeignMethod]
    package var fields: [JVMForeignField] = []
    package var bridgeMethods: [JVMForeignMethod] = []
    package var defaultArgumentMethods: [JVMForeignMethod] = []
    package var metroAccessors: [JVMForeignMethod] = []
    package var classTypeParameterNames: [String] = []
    package var javaClassTypeParameterBounds: [String: [String]] = [:]
    package var kotlinTypeParameterVariance: [String: String] = [:]
    package var genericSignature: String?
    package var genericSupertypeSignatures: [String: String] = [:]
    package var innerClasses: [JVMInnerClassInfo] = []
    package var hasInnerClassesAttribute = false
    package var hasEnclosingMethod = false
    package var isKotlinFileFacade: Bool?
    package var kotlinSealedSubclasses: [String] = []
    package var isKotlinObject = false
    package var kotlinReadOnlyCollectionSupertypes: [String: String] = [:]
    package var kotlinComparableSupertype: String?
    package var kotlinParameterizedSupertypes: [String: [String]] = [:]
    package var kotlinSupertypes: [String: String] = [:]
    package var kotlinLoweredConstructors: [(source: JVMKotlinValueConstructor, entry: JVMForeignMethod, defaults: JVMForeignMethod?)] = []
    package var kotlinValueClassConstructors: [(source: JVMKotlinValueConstructor, adapter: JVMForeignMethod)] = []
    package var annotations: [JVMAnnotation] = []
    package var hasKotlinMetadata = false
    package var kotlinAnnotationVarargElementNames: Set<String> = []
    package var kotlinStaticProperties: [String: (getter: JVMForeignMethod, isNullable: Bool)] = [:]
    package var kotlinMemberProperties: [String: (getter: JVMForeignMethod, setter: JVMForeignMethod?, hiddenSetter: JVMForeignMethod?, isVar: Bool, sourceType: String)] = [:]
    package var kotlinHiddenProperties: Set<String> = []
    package var kotlinMovedInterfaceCompanionProperties: Set<String> = []
    package var kotlinFieldProperties: [String: JVMKotlinFieldProperty] = [:]
    package var kotlinTopLevelConstants: [String: String] = [:]
    package var kotlinTopLevelProperties: [(source: JVMKotlinTopLevelProperty, getter: JVMForeignMethod)] = []
    package var kotlinMultifileParts: [String] = []
    package var isKotlinMultifilePart = false

    package init(
        name: String,
        flags: UInt16,
        superclass: String? = nil,
        interfaces: [String],
        methods: [JVMForeignMethod],
        fields: [JVMForeignField] = [],
        bridgeMethods: [JVMForeignMethod] = [],
        defaultArgumentMethods: [JVMForeignMethod] = [],
        metroAccessors: [JVMForeignMethod] = [],
        classTypeParameterNames: [String] = [],
        javaClassTypeParameterBounds: [String: [String]] = [:],
        kotlinTypeParameterVariance: [String: String] = [:],
        genericSignature: String? = nil,
        genericSupertypeSignatures: [String: String] = [:],
        innerClasses: [JVMInnerClassInfo] = [],
        hasInnerClassesAttribute: Bool = false,
        hasEnclosingMethod: Bool = false,
        isKotlinFileFacade: Bool? = nil,
        kotlinSealedSubclasses: [String] = [],
        isKotlinObject: Bool = false,
        kotlinReadOnlyCollectionSupertypes: [String: String] = [:],
        kotlinComparableSupertype: String? = nil,
        kotlinParameterizedSupertypes: [String: [String]] = [:],
        kotlinSupertypes: [String: String] = [:],
        kotlinLoweredConstructors: [(source: JVMKotlinValueConstructor, entry: JVMForeignMethod, defaults: JVMForeignMethod?)] = [],
        kotlinValueClassConstructors: [(source: JVMKotlinValueConstructor, adapter: JVMForeignMethod)] = [],
        annotations: [JVMAnnotation] = [],
        hasKotlinMetadata: Bool = false,
        kotlinAnnotationVarargElementNames: Set<String> = [],
        kotlinStaticProperties: [String: (getter: JVMForeignMethod, isNullable: Bool)] = [:],
        kotlinMemberProperties: [String: (getter: JVMForeignMethod, setter: JVMForeignMethod?, hiddenSetter: JVMForeignMethod?, isVar: Bool, sourceType: String)] = [:],
        kotlinHiddenProperties: Set<String> = [],
        kotlinMovedInterfaceCompanionProperties: Set<String> = [],
        kotlinFieldProperties: [String: JVMKotlinFieldProperty] = [:],
        kotlinTopLevelConstants: [String: String] = [:],
        kotlinTopLevelProperties: [(source: JVMKotlinTopLevelProperty, getter: JVMForeignMethod)] = [],
        kotlinMultifileParts: [String] = [],
        isKotlinMultifilePart: Bool = false
    ) {
        self.name = name
        self.flags = flags
        self.superclass = superclass
        self.interfaces = interfaces
        self.methods = methods
        self.fields = fields
        self.bridgeMethods = bridgeMethods
        self.defaultArgumentMethods = defaultArgumentMethods
        self.metroAccessors = metroAccessors
        self.classTypeParameterNames = classTypeParameterNames
        self.javaClassTypeParameterBounds = javaClassTypeParameterBounds
        self.kotlinTypeParameterVariance = kotlinTypeParameterVariance
        self.genericSignature = genericSignature
        self.genericSupertypeSignatures = genericSupertypeSignatures
        self.innerClasses = innerClasses
        self.hasInnerClassesAttribute = hasInnerClassesAttribute
        self.hasEnclosingMethod = hasEnclosingMethod
        self.isKotlinFileFacade = isKotlinFileFacade
        self.kotlinSealedSubclasses = kotlinSealedSubclasses
        self.isKotlinObject = isKotlinObject
        self.kotlinReadOnlyCollectionSupertypes = kotlinReadOnlyCollectionSupertypes
        self.kotlinComparableSupertype = kotlinComparableSupertype
        self.kotlinParameterizedSupertypes = kotlinParameterizedSupertypes
        self.kotlinSupertypes = kotlinSupertypes
        self.kotlinLoweredConstructors = kotlinLoweredConstructors
        self.kotlinValueClassConstructors = kotlinValueClassConstructors
        self.annotations = annotations
        self.hasKotlinMetadata = hasKotlinMetadata
        self.kotlinAnnotationVarargElementNames = kotlinAnnotationVarargElementNames
        self.kotlinStaticProperties = kotlinStaticProperties
        self.kotlinMemberProperties = kotlinMemberProperties
        self.kotlinHiddenProperties = kotlinHiddenProperties
        self.kotlinMovedInterfaceCompanionProperties = kotlinMovedInterfaceCompanionProperties
        self.kotlinFieldProperties = kotlinFieldProperties
        self.kotlinTopLevelConstants = kotlinTopLevelConstants
        self.kotlinTopLevelProperties = kotlinTopLevelProperties
        self.kotlinMultifileParts = kotlinMultifileParts
        self.isKotlinMultifilePart = isKotlinMultifilePart
    }

    package var isInterface: Bool { flags & 0x0200 != 0 }
    package var isAnnotation: Bool { flags & 0x2000 != 0 }
    package var repeatableAnnotationContainer: String? {
        guard isAnnotation,
              let repeatable = annotations.first(where: { $0.descriptor == "Ljava/lang/annotation/Repeatable;" }),
              case let .classType(container)? = repeatable.values.first(where: { $0.0 == "value" })?.1,
              container.hasPrefix("L"), container.hasSuffix(";") else { return nil }
        return String(container.dropFirst().dropLast())
    }

    package func isRuntimeStaticField(_ field: JVMForeignField) -> Bool {
        isKotlinFileFacade == nil && field.isPublic && field.isStatic
            && (!field.isFinal || field.constantValue == nil) && field.access & 0x5000 == 0
    }

    package func isRuntimeInstanceField(_ field: JVMForeignField) -> Bool {
        isKotlinFileFacade != true && !field.isStatic && field.access & 0x1000 == 0
            && (field.isPublic || field.isPackagePrivate || field.isProtected)
            && kotlinMemberProperties[field.name] == nil
            && !kotlinHiddenProperties.contains(field.name)
    }
}

package struct JVMInnerClassInfo {
    package let name: String
    package let outerName: String?
    package let innerName: String?
    package let access: UInt16

    package init(
        name: String,
        outerName: String?,
        innerName: String?,
        access: UInt16
    ) {
        self.name = name
        self.outerName = outerName
        self.innerName = innerName
        self.access = access
    }

}

package struct JVMForeignField {
    package let name: String
    package let descriptor: String
    package let access: UInt16
    /// `ConstantValue` attribute payload for `static final` fields, when the
    /// classfile carries one. Used to emit Kotlin `const`-style literals.
    package var constantValue: JVMFieldConstant?
    package var genericSignature: String?
    package var annotations: [JVMAnnotation] = []
    /// Collected from a supertype rather than declared on this classfile.
    package var inherited = false

    package init(
        name: String,
        descriptor: String,
        access: UInt16,
        constantValue: JVMFieldConstant? = nil,
        genericSignature: String? = nil,
        annotations: [JVMAnnotation] = [],
        inherited: Bool = false
    ) {
        self.name = name
        self.descriptor = descriptor
        self.access = access
        self.constantValue = constantValue
        self.genericSignature = genericSignature
        self.annotations = annotations
        self.inherited = inherited
    }

    package var isStatic: Bool { access & 8 != 0 }
    package var isPublic: Bool { access & 1 != 0 }
    package var isProtected: Bool { access & 0x0007 == 0x0004 }
    package var isPackagePrivate: Bool { access & 0x0007 == 0 }
    package var isFinal: Bool { access & 16 != 0 }
    package var isEnumEntry: Bool { access & 0x4009 == 0x4009 }
}

/// A `ConstantValue` field attribute resolved through the constant pool.
package enum JVMFieldConstant {
    case int(Int32), long(Int64), float(Float), double(Double), string(String)
}
