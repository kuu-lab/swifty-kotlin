extension LeanParser {
    enum JVMReifiedTypeShape: UInt8 {
        case concrete = 0
        case plainParameter = 1
        case reifiedParameter = 2
        case arrayWithoutArgument = 3
        case invariantArray = 4
        case outArray = 5
        case inArray = 6
        case starArray = 7
    }

    enum JVMReifiedTypeStep: UInt8 {
        case reject = 0
        case accept = 1
        case useParameter = 2
        case visitElement = 3
    }

    private static let jvmReifiedTypeBinding = JVMReifiedTypeScalar(resolve: resolveFeatureSymbol)

    static func jvmReifiedTypeStep(for shape: JVMReifiedTypeShape) -> JVMReifiedTypeStep {
        let result = jvmReifiedTypeBinding?.call(JVMReifiedTypeInput(shape: shape.rawValue))
        return requireLeanResult(result.flatMap { JVMReifiedTypeStep(rawValue: $0.step) })
    }
}
