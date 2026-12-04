func adaptedValueSignature(
    _ function: JVMFunction,
    reference: JVMFunctionReference,
    receiverOffset: Int,
    values: [String: (underlying: String, input: String, parameters: [String])]
) throws -> String? {
    guard let signature = function.genericSignature, receiverOffset >= 0 else { return nil }

    var request: [UInt64] = [UInt64(receiverOffset)]
    func append(_ text: String) {
        request.append(UInt64(text.utf8.count))
        request.append(contentsOf: text.utf8.lazy.map(UInt64.init))
    }
    func appendCarrier(named name: String?) {
        guard let name, let info = values[name] else {
            request.append(0)
            return
        }
        request.append(1)
        append(info.underlying)
        append(info.input)
        request.append(UInt64(info.parameters.count))
        info.parameters.forEach(append)
    }
    func appendLogicalType(_ type: JVMValueType) {
        append(type.descriptor)
        appendCarrier(named: type.referenceName)
    }

    append(signature)
    request.append(UInt64(function.reference.parameters.count))
    function.reference.parameters.forEach(appendLogicalType)
    appendLogicalType(function.reference.result)
    request.append(UInt64(reference.parameters.count))
    reference.parameters.forEach { append($0.descriptor) }
    append(reference.result.descriptor)
    appendCarrier(named: reference.owner)

    func run(outputLimit: Int) throws -> JVMValueGenericSignatureResult {
        guard let result = LeanParser.runScan(
            JVMValueGenericSignatureInput(values: request, outputLimit: UInt64(outputLimit)),
            capacityBoost: max(0, outputLimit - request.count)
        ) else {
            throw JVMFrontendError(message: "Unable to run the bundled Lean JVM value-class signature adapter. Run Scripts/build_lean.sh and rebuild the compiler.")
        }
        return result
    }

    var result = try run(outputLimit: request.count)
    guard result.valid else { return nil }
    if let count = Int(exactly: result.count), count > request.count {
        result = try run(outputLimit: count)
    }
    guard result.valid, UInt64(result.output.count) == result.count else {
        throw JVMFrontendError(message: "Invalid output from the bundled Lean JVM value-class signature adapter.")
    }
    return String(decoding: result.output.map { UInt8(truncatingIfNeeded: $0) }, as: UTF8.self)
}
