extension LeanParser {
    static func inheritedInterfaceAccessorStep(
        accessors: (getter: Bool, setter: Bool),
        supportsSetter: Bool,
        candidateIsMutable: Bool,
        getterMatches: Bool,
        setterMatches: Bool
    ) -> (accessors: (getter: Bool, setter: Bool), isComplete: Bool) {
        let result = requireLeanResult(bindings?.scalars.inheritedInterfaceAccessors.call(
            InheritedInterfaceAccessorsInput(
                needsGetter: accessors.getter,
                needsSetter: accessors.setter,
                supportsSetter: supportsSetter,
                candidateIsMutable: candidateIsMutable,
                getterMatches: getterMatches,
                setterMatches: setterMatches
            )
        ))
        return ((result.needsGetter, result.needsSetter), result.isComplete)
    }
}
