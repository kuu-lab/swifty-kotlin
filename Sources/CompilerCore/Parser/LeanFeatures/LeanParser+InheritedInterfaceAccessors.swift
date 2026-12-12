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
                needsGetter: accessors.getter ? 1 : 0,
                needsSetter: accessors.setter ? 1 : 0,
                supportsSetter: supportsSetter ? 1 : 0,
                candidateIsMutable: candidateIsMutable ? 1 : 0,
                getterMatches: getterMatches ? 1 : 0,
                setterMatches: setterMatches ? 1 : 0
            )
        ))
        return ((result.needsGetter == 1, result.needsSetter == 1), result.isComplete == 1)
    }
}
