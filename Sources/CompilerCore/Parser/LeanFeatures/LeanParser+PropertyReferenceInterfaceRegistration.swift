import Foundation

extension LeanParser {
    private static let propertyReferenceInterfaceRegistrationScalar: PropertyReferenceInterfaceRegistrationScalar? = {
        PropertyReferenceInterfaceRegistrationScalar(resolve: resolveFeatureSymbol)
    }()

    static func propertyReferenceInterfaceRegistration(
        methodKind: UInt8,
        setterAvailable: UInt8,
        implementationReturnsString: UInt8,
        interfaceSignatureAvailable: UInt8
    ) -> UInt8? {
        propertyReferenceInterfaceRegistrationScalar?.call(
            PropertyReferenceInterfaceRegistrationInput(
                methodKind: methodKind,
                setterAvailable: setterAvailable,
                implementationReturnsString: implementationReturnsString,
                interfaceSignatureAvailable: interfaceSignatureAvailable
            )
        )?.tag
    }
}
