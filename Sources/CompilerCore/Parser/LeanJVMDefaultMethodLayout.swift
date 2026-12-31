import CompilerJVMABI

package struct JVMDefaultMethodLayout {
    package let parameters: [JVMValueType]
    package let receiverIndex: Int?
    package let originalIndices: Range<Int>
    package let maskIndices: Range<Int>

    package init?(receiver: JVMValueType?, original: [JVMValueType], valueParameterCount: Int, isSuspend: Bool = false) {
        let plan = requireLeanResult(LeanParser.runWordBatch([JVMDefaultMethodLayoutInput(
            parameterCount: UInt64(original.count),
            parameterSlots: UInt64(original.reduce(0) { $0 + $1.width }),
            valueParameterCount: UInt64(valueParameterCount),
            hasReceiver: receiver != nil,
            hasContinuation: isSuspend
        )])?.first)
        guard plan.valid else { return nil }

        originalIndices = Int(plan.parameterStart)..<Int(plan.maskStart)
        maskIndices = Int(plan.maskStart)..<Int(plan.markerIndex)
        receiverIndex = receiver.map { _ in Int(plan.parameterStart) - 1 }

        var parameters = original
        if let receiver, let receiverIndex { parameters.insert(receiver, at: receiverIndex) }
        parameters.insert(contentsOf: repeatElement(.int, count: maskIndices.count), at: maskIndices.lowerBound)
        parameters.insert(.reference("java/lang/Object", nullable: true), at: maskIndices.upperBound)
        self.parameters = parameters
    }
}
