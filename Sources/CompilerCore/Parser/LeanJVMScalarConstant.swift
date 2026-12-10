package enum LeanJVMScalarConstant {
    package enum Form: UInt8 {
        case int32 = 1
        case long64 = 2
        case float32 = 3
        case double64 = 4
    }

    package enum Failure: Error {
        case unavailable
    }

    package struct Plan: Equatable {
        package let form: Form
        package let type: JVMValueType
        package let bits: UInt64
    }

    // Frame layout shared with ParserProofs.Runtime.JVMScalarConstant:
    // a big-endian u32 component count, then per component a big-endian
    // u32 byte length followed by the UTF-8 bytes, then the member bytes.
    private static func frame(components: [String], member: String) -> [UInt8] {
        var bytes: [UInt8] = []
        func u32(_ value: Int) {
            bytes.append(UInt8(truncatingIfNeeded: value >> 24))
            bytes.append(UInt8(truncatingIfNeeded: value >> 16))
            bytes.append(UInt8(truncatingIfNeeded: value >> 8))
            bytes.append(UInt8(truncatingIfNeeded: value))
        }
        u32(components.count)
        for component in components {
            let utf8 = Array(component.utf8)
            u32(utf8.count)
            bytes.append(contentsOf: utf8)
        }
        bytes.append(contentsOf: member.utf8)
        return bytes
    }

    private static func type(tag: UInt8) -> JVMValueType? {
        switch tag {
        case 0: .int
        case 1: .long
        case 2: .float
        case 3: .double
        case 5: .byte
        case 6: .short
        case 7: .char
        case 8: .uint
        case 9: .ulong
        case 10: .ubyte
        case 11: .ushort
        default: nil
        }
    }

    static func plan(
        components: [String], member: String, nonUserOrigin: Bool
    ) -> Result<Plan?, Failure> {
        guard let result = LeanParser.runScan(JVMScalarConstantInput(
            bytes: frame(components: components, member: member),
            nonUserOrigin: nonUserOrigin
        )) else { return .failure(.unavailable) }
        if result.form == 0 { return .success(nil) }
        guard let form = Form(rawValue: result.form), let type = type(tag: result.typeTag) else {
            return .failure(.unavailable)
        }
        return .success(Plan(form: form, type: type, bits: result.bits))
    }
}
