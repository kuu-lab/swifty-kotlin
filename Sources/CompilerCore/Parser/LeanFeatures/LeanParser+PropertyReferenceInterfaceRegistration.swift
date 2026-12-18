import Foundation

extension LeanParser {
    private static let propertyReferenceInterfaceRegistrationScalar: PropertyReferenceInterfaceRegistrationScalar? = {
        PropertyReferenceInterfaceRegistrationScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceInterfaceRegistration(
        methodKind: UInt8,
        setterAvailable: Bool,
        implementationReturnsString: Bool,
        interfaceSignatureAvailable: Bool
    ) -> LeanBindings.PropertyReferenceInterfaceRegistration.Route? {
        propertyReferenceInterfaceRegistrationScalar?.call(
            PropertyReferenceInterfaceRegistrationInput(
                methodKind: methodKind,
                setterAvailable: setterAvailable,
                implementationReturnsString: implementationReturnsString,
                interfaceSignatureAvailable: interfaceSignatureAvailable
            )
        )?.route
    }
}
