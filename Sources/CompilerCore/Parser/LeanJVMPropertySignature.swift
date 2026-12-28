package enum LeanJVMPropertySignature {
    package enum FieldSource: UInt8 {
        case none = 0
        case delegateField = 1
        case backingField = 2
        case relocatedField = 3
        case constant = 4
    }

    package struct Plan {
        package let fieldSource: FieldSource
        package let emitAnnotationsMethod: Bool
        package let emitGetter: Bool
        package let emitSetter: Bool
    }

    private static let binding = JVMPropertySignatureScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func plan(
        hasDelegateField: Bool,
        hasBackingField: Bool,
        hasRelocatedField: Bool,
        isConst: Bool,
        hasAnnotationsMethod: Bool,
        hasGetter: Bool,
        hasSetterReference: Bool
    ) -> Plan? {
        let input = JVMPropertySignatureInput(
            hasDelegateField: hasDelegateField ? 1 : 0,
            hasBackingField: hasBackingField ? 1 : 0,
            hasRelocatedField: hasRelocatedField ? 1 : 0,
            isConst: isConst ? 1 : 0,
            hasAnnotationsMethod: hasAnnotationsMethod ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasSetterReference: hasSetterReference ? 1 : 0
        )
        guard let result = binding?.call(input),
              let fieldSource = FieldSource(rawValue: result.fieldSource) else { return nil }
        return Plan(
            fieldSource: fieldSource,
            emitAnnotationsMethod: result.emitAnnotationsMethod == 1,
            emitGetter: result.emitGetter == 1,
            emitSetter: result.emitSetter == 1
        )
    }
}
