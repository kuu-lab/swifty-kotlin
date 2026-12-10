struct LeanFunctionTypeDescriptionFacts {
    let parameterTypeNames: [String]
    let returnTypeName: String
    let isSuspend: Bool
}

struct LeanFunctionSignatureDescriptionFacts {
    let receiverTypeName: String?
    let parameterTypeNames: [String]
    let returnTypeName: String
}

enum LeanCallableReferenceTargetKind: UInt64 {
    case missing = 0
    case constructor = 1
    case other = 2
}

enum LeanPropertyReferenceOwnerKind: UInt64 {
    case none = 0
    case `class` = 1
    case interface = 2
    case object = 3
    case enumClass = 4
    case annotationClass = 5
    case other = 6
}

extension LeanParser {
    private static func appendDescriptionU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendDescriptionBool(_ bytes: inout [UInt8], _ value: Bool) {
        appendDescriptionU64(&bytes, value ? 1 : 0)
    }

    private static func appendDescriptionString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendDescriptionU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendDescriptionOptionalString(_ bytes: inout [UInt8], _ string: String?) {
        guard let string else {
            appendDescriptionU64(&bytes, 0)
            return
        }
        appendDescriptionU64(&bytes, 1)
        appendDescriptionString(&bytes, string)
    }

    private static func appendDescriptionStringList(_ bytes: inout [UInt8], _ strings: [String]) {
        appendDescriptionU64(&bytes, UInt64(strings.count))
        for string in strings {
            appendDescriptionString(&bytes, string)
        }
    }

    private static func decodeDescriptionString(_ words: [UInt64]) -> String? {
        guard let byteCountWord = words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        let packed = Array(words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            bytes.append(UInt8((word >> shift) & 0xff))
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // Transport layout: strings are UInt64-length-prefixed UTF-8, booleans are
    // one UInt64, and optional strings are a presence UInt64 followed by the
    // string when present. Lean validates exact input consumption and returns
    // a zero byte count for malformed input.
    static func renderFunctionReferenceDescription(
        name: String,
        targetKind: LeanCallableReferenceTargetKind,
        targetIsMemberExtension: Bool,
        callableType: LeanFunctionTypeDescriptionFacts?,
        signature: LeanFunctionSignatureDescriptionFacts?,
        ownerReceiverTypeName: String?,
        innerConstructorOuterTypeName: String?
    ) -> String {
        var bytes: [UInt8] = []
        appendDescriptionString(&bytes, name)
        appendDescriptionU64(&bytes, targetKind.rawValue)
        appendDescriptionBool(&bytes, targetIsMemberExtension)
        appendDescriptionBool(&bytes, callableType != nil)
        if let callableType {
            appendDescriptionStringList(&bytes, callableType.parameterTypeNames)
            appendDescriptionString(&bytes, callableType.returnTypeName)
            appendDescriptionBool(&bytes, callableType.isSuspend)
        }
        appendDescriptionBool(&bytes, signature != nil)
        if let signature {
            appendDescriptionOptionalString(&bytes, signature.receiverTypeName)
            appendDescriptionStringList(&bytes, signature.parameterTypeNames)
            appendDescriptionString(&bytes, signature.returnTypeName)
        }
        appendDescriptionOptionalString(&bytes, ownerReceiverTypeName)
        appendDescriptionOptionalString(&bytes, innerConstructorOuterTypeName)

        let result = requireLeanResult(runScan(FunctionReferenceDescriptionInput(bytes: bytes)))
        return requireLeanResult(decodeDescriptionString(result.words))
    }

    static func renderPropertyReferenceDescription(
        memberName: String,
        isMutable: Bool,
        returnTypeName: String,
        hasPropertySymbol: Bool,
        ownerKind: LeanPropertyReferenceOwnerKind,
        ownerQualifiedName: String,
        extensionReceiverTypeName: String?
    ) -> String {
        var bytes: [UInt8] = []
        appendDescriptionString(&bytes, memberName)
        appendDescriptionBool(&bytes, isMutable)
        appendDescriptionString(&bytes, returnTypeName)
        appendDescriptionBool(&bytes, hasPropertySymbol)
        appendDescriptionU64(&bytes, ownerKind.rawValue)
        appendDescriptionString(&bytes, ownerQualifiedName)
        appendDescriptionOptionalString(&bytes, extensionReceiverTypeName)

        let result = requireLeanResult(runScan(PropertyReferenceDescriptionInput(bytes: bytes)))
        return requireLeanResult(decodeDescriptionString(result.words))
    }
}
