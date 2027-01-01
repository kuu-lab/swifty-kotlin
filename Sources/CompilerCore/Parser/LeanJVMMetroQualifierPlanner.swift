import CompilerJVMABI

/// Canonical Metro qualifier key from authored values and imported defaults.
package enum LeanJVMMetroQualifierPlanner {
    package static func key(
        _ annotation: CompilerJVMABI.JVMAnnotation,
        defaults: (String) -> [(String, CompilerJVMABI.JVMAnnotationValue)]
    ) -> String {
        String(decoding: requireLeanResult(LeanParser.metroQualifierKey(serializedMetroQualifier(annotation, defaults: defaults))), as: UTF8.self)
    }

    private static func appendBE32(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes.append(UInt8(truncatingIfNeeded: value >> 24))
        bytes.append(UInt8(truncatingIfNeeded: value >> 16))
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        bytes.append(UInt8(truncatingIfNeeded: value))
    }

    private static func appendBE64(_ value: UInt64, to bytes: inout [UInt8]) {
        appendBE32(UInt32(truncatingIfNeeded: value >> 32), to: &bytes)
        appendBE32(UInt32(truncatingIfNeeded: value), to: &bytes)
    }

    private static func appendSerializedString(_ text: String, to bytes: inout [UInt8]) {
        let utf8 = Array(text.utf8)
        appendBE32(UInt32(utf8.count), to: &bytes)
        bytes.append(contentsOf: utf8)
    }

    private static func serializedMetroQualifier(_ annotation: CompilerJVMABI.JVMAnnotation, defaults: (String) -> [(String, CompilerJVMABI.JVMAnnotationValue)]) -> [UInt8] {
        let name = String(annotation.descriptor.dropFirst().dropLast())
        var entries = defaults(name)
        entries.append(contentsOf: annotation.values)

        var bytes: [UInt8] = []
        appendSerializedString(annotation.descriptor, to: &bytes)
        appendBE32(UInt32(entries.count), to: &bytes)
        for (name, value) in entries {
            appendSerializedString(name, to: &bytes)
            appendSerializedValue(value, to: &bytes, defaults: defaults)
        }
        return bytes
    }

    private static func appendSerializedValue(_ value: CompilerJVMABI.JVMAnnotationValue, to bytes: inout [UInt8], defaults: (String) -> [(String, CompilerJVMABI.JVMAnnotationValue)]) {
        switch value {
        case let .constant(constant):
            switch constant {
            case let .string(text):
                bytes.append(0)
                appendSerializedString(text, to: &bytes)
            case let .int(number):
                bytes.append(1)
                appendBE32(UInt32(bitPattern: number), to: &bytes)
            case let .long(number):
                bytes.append(2)
                appendBE64(UInt64(bitPattern: number), to: &bytes)
            case let .float(number):
                bytes.append(3)
                appendBE32(number.bitPattern, to: &bytes)
            case let .double(number):
                bytes.append(4)
                appendBE64(number.bitPattern, to: &bytes)
            case let .boolean(flag):
                bytes.append(5)
                bytes.append(flag ? 1 : 0)
            case .null:
                bytes.append(6)
            }
        case let .integral(number, tag):
            bytes.append(7)
            bytes.append(tag)
            appendBE32(UInt32(bitPattern: number), to: &bytes)
        case let .classType(name):
            bytes.append(8)
            appendSerializedString(name, to: &bytes)
        case let .enumEntry(owner, entry):
            bytes.append(9)
            appendSerializedString(owner, to: &bytes)
            appendSerializedString(entry, to: &bytes)
        case let .array(elements):
            bytes.append(10)
            appendBE32(UInt32(elements.count), to: &bytes)
            for element in elements { appendSerializedValue(element, to: &bytes, defaults: defaults) }
        case let .annotation(annotation):
            bytes.append(11)
            bytes.append(contentsOf: serializedMetroQualifier(annotation, defaults: defaults))
        }
    }
}
