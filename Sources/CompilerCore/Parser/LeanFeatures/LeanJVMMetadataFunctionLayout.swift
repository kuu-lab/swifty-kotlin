package struct JVMMetadataFunctionLayout {
    package enum ArgumentGroup: UInt64 {
        case context = 0
        case receiver = 1
        case values = 2
        case result = 3
        case continuation = 4
        case nullableAny = 5
    }

    package let arity: UInt64
    package let flags: Int
    package let extensionAnnotation: Bool
    package let contextAnnotation: Bool
    package let argumentGroups: [ArgumentGroup]

    package static func plan(
        contextCount: Int, valueCount: Int, hasReceiver: Bool, isSuspend: Bool
    ) -> Self {
        guard let result = LeanParser.runScan(JVMMetadataFunctionLayoutInput(
            contextCount: UInt64(contextCount), valueCount: UInt64(valueCount),
            hasReceiver: hasReceiver, isSuspend: isSuspend
        )) else {
            preconditionFailure("Lean JVM metadata function layout unavailable")
        }
        return Self(
            arity: result.arity,
            flags: Int(result.flags),
            extensionAnnotation: result.extensionAnnotation,
            contextAnnotation: result.contextAnnotation,
            argumentGroups: result.argumentGroups.map { raw in
                guard let group = ArgumentGroup(rawValue: raw) else {
                    preconditionFailure("Invalid Lean JVM metadata function argument group")
                }
                return group
            }
        )
    }
}
