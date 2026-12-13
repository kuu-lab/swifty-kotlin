package enum LeanJVMMetadataFlags {
    private static let methodBinding = JVMMetadataMethodFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let propertyBinding = JVMMetadataPropertyFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let classBinding = JVMMetadataClassFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let typeAliasBinding = JVMMetadataTypeAliasFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let parameterBinding = JVMMetadataParameterFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)

    private static func bit(_ value: Bool) -> UInt8 { value ? 1 : 0 }

    package static func method(
        _ method: JVMFunction,
        constructor: Bool = false,
        customAccessor: Bool = false,
        inlineAccessor: Bool = false
    ) -> Int? {
        methodBinding?.call(JVMMetadataMethodFlagsInput(
            access: method.access ?? 0,
            hasAccess: bit(method.access != nil),
            isPrivate: bit(method.isPrivate),
            isInternal: bit(method.isInternal),
            isAbstract: bit(method.isAbstract),
            hasAnnotations: bit(!method.annotations.isEmpty),
            isOperator: bit(method.isOperator),
            isInfix: bit(method.isInfix),
            isInline: bit(method.isInline),
            isSuspend: bit(method.isSuspend),
            isConstructor: bit(constructor),
            isSecondary: bit(method.isSecondaryConstructor),
            isCustomAccessor: bit(customAccessor),
            isInlineAccessor: bit(inlineAccessor)
        )).map { Int($0.flags) }
    }

    package static func property(
        _ property: JVMProperty, getter: JVMFunction?, hasSetter: Bool
    ) -> (flags: Int, jvmFlags: Int)? {
        propertyBinding?.call(JVMMetadataPropertyFlagsInput(
            getterAccess: getter?.access ?? 0,
            isPrivate: bit(property.modifiers.contains(.private)),
            isProtected: bit(property.modifiers.contains(.protected)),
            isInternal: bit(property.modifiers.contains(.internal)),
            isGetterAbstract: bit(getter?.isAbstract == true),
            isConst: bit(property.modifiers.contains(.const)),
            hasAnnotationsMethod: bit(property.annotationsMethod != nil),
            hasSetter: bit(hasSetter),
            isLateinit: bit(property.modifiers.contains(.lateinit)),
            hasDelegate: bit(property.delegateSymbol != nil),
            isMovedFromInterfaceCompanion: bit(property.isMovedFromInterfaceCompanion)
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func classDeclaration(_ type: JVMClass) -> (flags: Int, jvmFlags: Int)? {
        classBinding?.call(JVMMetadataClassFlagsInput(
            access: type.access,
            isPrivate: bit(type.modifiers.contains(.private)),
            isProtected: bit(type.modifiers.contains(.protected)),
            isInternal: bit(type.modifiers.contains(.internal)),
            isSealed: bit(type.isSealed),
            isInterface: bit(type.isInterface),
            hasAnnotations: bit(!type.annotations.isEmpty),
            isValue: bit(type.isValue),
            isFunInterface: bit(type.isFunInterface),
            isData: bit(type.isData),
            isInner: bit(type.isInner),
            isCompanion: bit(type.isCompanion),
            isObject: bit(type.isObject),
            isEnum: bit(type.isEnum),
            isAnnotation: bit(type.isAnnotation)
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func typeAlias(_ alias: JVMTypeAlias) -> Int? {
        typeAliasBinding?.call(JVMMetadataTypeAliasFlagsInput(
            isPrivate: bit(alias.modifiers.contains(.private)),
            isProtected: bit(alias.modifiers.contains(.protected)),
            isInternal: bit(alias.modifiers.contains(.internal)),
            hasAnnotations: bit(!alias.annotations.isEmpty)
        )).map { Int($0.flags) }
    }

    package static func parameter(
        requiresNoinline: Bool, hasDefaultValue: Bool, hasAnnotations: Bool
    ) -> Int? {
        parameterBinding?.call(JVMMetadataParameterFlagsInput(
            usesInlineModifier: bit(requiresNoinline),
            hasDefaultValue: bit(hasDefaultValue),
            hasAnnotations: bit(hasAnnotations)
        )).map { Int($0.flags) }
    }
}
