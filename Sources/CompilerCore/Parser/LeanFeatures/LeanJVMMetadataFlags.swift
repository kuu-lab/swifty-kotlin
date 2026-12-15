package enum LeanJVMMetadataFlags {
    private static let methodBinding = JVMMetadataMethodFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let propertyBinding = JVMMetadataPropertyFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let classBinding = JVMMetadataClassFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let typeAliasBinding = JVMMetadataTypeAliasFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let parameterBinding = JVMMetadataParameterFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func method(
        _ method: JVMFunction,
        constructor: Bool = false,
        customAccessor: Bool = false,
        inlineAccessor: Bool = false
    ) -> Int? {
        methodBinding?.call(JVMMetadataMethodFlagsInput(
            access: method.access ?? 0,
            hasAccess: method.access != nil,
            isPrivate: method.isPrivate,
            isInternal: method.isInternal,
            isAbstract: method.isAbstract,
            hasAnnotations: !method.annotations.isEmpty,
            isOperator: method.isOperator,
            isInfix: method.isInfix,
            isInline: method.isInline,
            isSuspend: method.isSuspend,
            isConstructor: constructor,
            isSecondary: method.isSecondaryConstructor,
            isCustomAccessor: customAccessor,
            isInlineAccessor: inlineAccessor
        )).map { Int($0.flags) }
    }

    package static func property(
        _ property: JVMProperty, getter: JVMFunction?, hasSetter: Bool
    ) -> (flags: Int, jvmFlags: Int)? {
        propertyBinding?.call(JVMMetadataPropertyFlagsInput(
            getterAccess: getter?.access ?? 0,
            isPrivate: property.modifiers.contains(.private),
            isProtected: property.modifiers.contains(.protected),
            isInternal: property.modifiers.contains(.internal),
            isGetterAbstract: getter?.isAbstract == true,
            isConst: property.modifiers.contains(.const),
            hasAnnotationsMethod: property.annotationsMethod != nil,
            hasSetter: hasSetter,
            isLateinit: property.modifiers.contains(.lateinit),
            hasDelegate: property.delegateSymbol != nil,
            isMovedFromInterfaceCompanion: property.isMovedFromInterfaceCompanion
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func classDeclaration(_ type: JVMClass) -> (flags: Int, jvmFlags: Int)? {
        classBinding?.call(JVMMetadataClassFlagsInput(
            access: type.access,
            isPrivate: type.modifiers.contains(.private),
            isProtected: type.modifiers.contains(.protected),
            isInternal: type.modifiers.contains(.internal),
            isSealed: type.isSealed,
            isInterface: type.isInterface,
            hasAnnotations: !type.annotations.isEmpty,
            isValue: type.isValue,
            isFunInterface: type.isFunInterface,
            isData: type.isData,
            isInner: type.isInner,
            isCompanion: type.isCompanion,
            isObject: type.isObject,
            isEnum: type.isEnum,
            isAnnotation: type.isAnnotation
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func typeAlias(_ alias: JVMTypeAlias) -> Int? {
        typeAliasBinding?.call(JVMMetadataTypeAliasFlagsInput(
            isPrivate: alias.modifiers.contains(.private),
            isProtected: alias.modifiers.contains(.protected),
            isInternal: alias.modifiers.contains(.internal),
            hasAnnotations: !alias.annotations.isEmpty
        )).map { Int($0.flags) }
    }

    package static func parameter(
        requiresNoinline: Bool, hasDefaultValue: Bool, hasAnnotations: Bool
    ) -> Int? {
        parameterBinding?.call(JVMMetadataParameterFlagsInput(
            usesInlineModifier: requiresNoinline,
            hasDefaultValue: hasDefaultValue,
            hasAnnotations: hasAnnotations
        )).map { Int($0.flags) }
    }
}
