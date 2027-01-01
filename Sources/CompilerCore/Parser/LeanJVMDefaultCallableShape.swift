package enum LeanJVMDefaultCallableShape {
    package static func parameterStart(
        parameterCount: Int,
        defaultParameterCount: Int,
        hasDispatch: Bool,
        hasExtension: Bool,
        isSuspend: Bool
    ) -> Int? {
        let input = JVMDefaultCallableShapeInput(
            parameterCount: UInt64(parameterCount),
            defaultParameterCount: UInt64(defaultParameterCount),
            hasDispatch: hasDispatch ? 1 : 0,
            hasExtension: hasExtension ? 1 : 0,
            isSuspend: isSuspend ? 1 : 0
        )
        let shape = requireLeanResult(LeanParser.runWordBatch([input])?.first)
        guard shape.parameterStartPlusOne != 0 else { return nil }
        return Int(shape.parameterStartPlusOne) - 1
    }
}
