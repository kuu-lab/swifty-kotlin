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

    package static func plan(for property: JVMProperty, hasGetter: Bool) -> Plan? {
        let input = JVMPropertySignatureInput(
            hasDelegateField: property.delegateField != nil ? 1 : 0,
            hasBackingField: property.field != nil ? 1 : 0,
            hasRelocatedField: property.relocatedField != nil ? 1 : 0,
            isConst: property.modifiers.contains(.const) ? 1 : 0,
            hasAnnotationsMethod: property.annotationsMethod != nil ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasSetterReference: property.setter != nil ? 1 : 0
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
