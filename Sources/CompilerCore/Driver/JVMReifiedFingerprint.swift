// This schema covers only the helper instruction families produced by
// reifiedCheckHelper and KTypeBuilder. It is not a general JVM IR serializer.
enum JVMReifiedFingerprint {
    static let namespace = "v1$"

    static func digest(
        owner: String, name: String, descriptor: String, body: JVMReifiedBody,
        patches: [JVMReifiedClone.Patch], helpers: [JVMFunction]
    ) throws -> String {
        var encoder = Encoder()
        encoder.string("kswiftk-reified-v1")
        encoder.string(owner)
        encoder.string(name)
        encoder.string(descriptor)
        encoder.integer(body.codeOffset)
        encoder.integer(body.codeSize)
        encoder.bytes(body.classBytes)
        encoder.integer(patches.count)
        for patch in patches {
            encoder.integer(patch.start)
            encoder.integer(patch.end)
            switch patch.operation {
            case let .anewarray(type):
                encoder.tag(1); encoder.string(type)
            case let .checkcast(type):
                encoder.tag(2); encoder.string(type)
            case let .checkcastNotNull(type, message):
                encoder.tag(3); encoder.string(type); encoder.string(message)
            case let .instanceOf(type):
                encoder.tag(4); encoder.string(type)
            case let .ldcClass(type):
                encoder.tag(5); encoder.string(type)
            case let .helperCall(name, descriptor, cast):
                encoder.tag(6); encoder.string(name); encoder.string(descriptor)
                encoder.optionalString(cast)
            }
        }
        encoder.integer(helpers.count)
        for helper in helpers {
            encoder.string(helper.reference.name)
            encoder.types(helper.reference.parameters)
            encoder.type(helper.reference.result)
            encoder.integer(Int(helper.access ?? 0))
            encoder.integer(helper.parameterCount)
            encoder.values(helper.locals)
            encoder.integer(helper.instructions.count)
            for instruction in helper.instructions {
                try encoder.instruction(instruction)
            }
        }
        return encoder.hasher.hexString()
    }

    private struct Encoder {
        var hasher = StableFNV1a64.Hasher()

        mutating func tag(_ value: UInt8) { hasher.update(bytes: [value]) }

        // Fixed-width big-endian signed representation, independent of host
        // word size and endianness. Every variable-length sequence is framed.
        mutating func integer(_ value: Int) {
            let bits = UInt64(bitPattern: Int64(value))
            hasher.update(bytes: (0..<8).reversed().map { UInt8(truncatingIfNeeded: bits >> ($0 * 8)) })
        }

        mutating func bytes<C: Collection>(_ value: C) where C.Element == UInt8 {
            integer(value.count)
            hasher.update(bytes: value)
        }

        mutating func string(_ value: String) { bytes(value.utf8) }

        mutating func optionalString(_ value: String?) {
            if let value { tag(1); string(value) } else { tag(0) }
        }

        mutating func type(_ value: JVMValueType) {
            // Descriptor alone erases unsigned, nullability and platform shape.
            string(value.descriptor)
            optionalString(value.unsignedName)
            tag(value.isNullable ? 1 : 0)
            tag(value.isPlatform ? 1 : 0)
            tag(value == .string ? 1 : 0)
            if case .unsignedArray = value { tag(1) } else { tag(0) }
        }

        mutating func types(_ values: [JVMValueType]) {
            integer(values.count)
            for value in values { type(value) }
        }

        mutating func value(_ value: JVMValue) {
            integer(value.slot); type(value.type)
        }

        mutating func values(_ values: [JVMValue]) {
            integer(values.count)
            for item in values { value(item) }
        }

        mutating func optionalValue(_ item: JVMValue?) {
            if let item { tag(1); value(item) } else { tag(0) }
        }

        mutating func instruction(_ instruction: JVMInstruction) throws {
            switch instruction {
            case let .constant(.null, result):
                tag(1); value(result)
            case let .constant(.boolean(bit), result):
                tag(2); tag(bit ? 1 : 0); value(result)
            case let .constant(.int(number), result):
                tag(3); integer(Int(number)); value(result)
            case let .referenceCompare(op, left, right, result) where op == .equal || op == .notEqual:
                tag(4); tag(op == .equal ? 0 : 1); value(left); value(right); value(result)
            case let .jumpIfFalse(flag, target):
                tag(5); value(flag); integer(target)
            case let .returnValue(result):
                tag(6); optionalValue(result)
            case let .label(label):
                tag(7); integer(label)
            case let .instanceOf(source, name, result):
                tag(8); value(source); string(name); value(result)
            case let .getStatic(field, result):
                tag(9); string(field.owner); string(field.name); type(field.type)
                integer(Int(field.access)); value(result)
            case let .classLiteral(name, result):
                tag(10); string(name); value(result)
            case let .foreignCall(method, receiver, arguments, result)
                where method.isStatic && !method.isInterface && !method.isSpecial && !method.isSuspend && receiver == nil:
                tag(11); string(method.owner); string(method.name); string(method.descriptor)
                types(method.parameters); type(method.result); values(arguments); optionalValue(result)
            case let .newArray(elementType, count, result):
                tag(12); type(elementType); value(count); value(result)
            case let .arraySet(array, index, source):
                tag(13); value(array); value(index); value(source)
            default:
                // A new helper instruction must acquire a semantic encoding
                // before it can share the content-addressed clone namespace.
                throw ReifiedUnsupported(message: "Cannot fingerprint an unsupported reified helper instruction.")
            }
        }
    }
}
