import Foundation
import CompilerCore
import RuntimeABI

enum JVMEmissionError: Error, CustomStringConvertible {
    case limit(String)
    case constantPoolPlannerUnavailable
    case metadataFlagsUnavailable
    case jarChecksumUnavailable
    case duplicateJarEntry(String)
    case runtimeBuildFailed(String)

    var description: String {
        switch self {
        case let .limit(message): message
        case .constantPoolPlannerUnavailable: "Unable to run the bundled Lean JVM constant pool planner."
        case .metadataFlagsUnavailable: "Unable to run the bundled Lean JVM metadata flag encoder."
        case .jarChecksumUnavailable: "Unable to run the bundled Lean JVM JAR checksum."
        case let .duplicateJarEntry(name): "Duplicate JVM JAR entry: \(name)."
        case let .runtimeBuildFailed(message): "Cannot build the bundled JVM runtime: \(message)"
        }
    }
}

struct JVMBytes {
    var data = Data()

    mutating func u1(_ value: UInt8) { data.append(value) }
    mutating func u2(_ value: UInt16) {
        let (high, low) = LeanJVMClassfileScalar.u2(value)
        u1(high)
        u1(low)
    }
    mutating func u4(_ value: UInt32) {
        let (b0, b1, b2, b3) = LeanJVMClassfileScalar.u4(value)
        u1(b0)
        u1(b1)
        u1(b2)
        u1(b3)
    }
}

private struct JVMBootstrapMethod: Hashable {
    let methodHandle: UInt16
    let arguments: [UInt16]
}

final class JVMConstantPool {
    private var entries: [Data] = []
    // Data keys preserve distinct UTF-16 spellings, unlike Swift String equality.
    private var indices: [Data: UInt16] = [:]
    private var bootstrapMethods: [JVMBootstrapMethod] = []
    private var bootstrapIndices: [JVMBootstrapMethod: UInt16] = [:]
    private(set) var referencedClassNames: Set<String> = []

    private func intern(_ entry: JVMBytes) throws -> UInt16 {
        guard let tag = entry.data.first,
              let placement = LeanJVMConstantPool.place(
                  occupied: UInt16(entries.count), existing: indices[entry.data], tag: tag
              )
        else {
            throw JVMEmissionError.constantPoolPlannerUnavailable
        }
        switch placement {
        case let .reuse(index):
            return index
        case let .insert(index, reservesSlot):
            entries.append(entry.data)
            if reservesSlot { entries.append(Data()) }
            indices[entry.data] = index
            return index
        case .full:
            throw JVMEmissionError.limit("JVM constant pool exceeds 65534 entries.")
        }
    }

    /// Starts an empty pool with the entries of `source` at their original
    /// indices, so bytecode copied from that class stays valid unchanged.
    func seed(_ source: JVMRawConstantPool) throws {
        guard entries.isEmpty else {
            throw JVMEmissionError.limit("JVM constant pool cannot be seeded.")
        }
        // The seeded class has no BootstrapMethods attribute, so Lean replaces
        // dynamic constants and call sites with same-size placeholders. Cloned
        // code never uses them: bodies with invokedynamic are not cloned.
        guard let plan = LeanJVMConstantPool.seedPlan(
            entries: source.entries.dropFirst().map { [UInt8]($0) }
        ) else {
            throw JVMEmissionError.constantPoolPlannerUnavailable
        }
        guard plan.valid else {
            throw JVMEmissionError.limit("JVM constant pool cannot be seeded.")
        }
        for planned in plan.entries {
            let entry = Data(planned.bytes)
            entries.append(entry)
            if planned.indexed { indices[entry] = UInt16(entries.count) }
        }
    }

    func utf8(_ value: String, kotlinLiteral: Bool = false) throws -> UInt16 {
        if !kotlinLiteral, value.contains("L"), value.contains(";") {
            referencedClassNames.formUnion(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: value))
        }
        let units = kotlinLiteral ? KotlinStringSurrogateEncoding.utf16CodeUnits(value) : Array(value.utf16)
        let encoded: [UInt8]
        do {
            encoded = try JVMModifiedUTF8.encode(units)
        } catch JVMModifiedUTF8.Failure.lengthLimit {
            throw JVMEmissionError.limit(JVMModifiedUTF8.Failure.lengthLimit.description)
        }
        var entry = JVMBytes()
        entry.u1(1); entry.u2(UInt16(encoded.count)); entry.data.append(contentsOf: encoded)
        return try intern(entry)
    }

    func single(_ tag: UInt8, _ index: UInt16) throws -> UInt16 {
        var entry = JVMBytes()
        entry.u1(tag); entry.u2(index)
        return try intern(entry)
    }

    func pair(_ tag: UInt8, _ first: UInt16, _ second: UInt16) throws -> UInt16 {
        var entry = JVMBytes()
        entry.u1(tag); entry.u2(first); entry.u2(second)
        return try intern(entry)
    }

    func classInfo(_ name: String) throws -> UInt16 {
        if name.hasPrefix("[") {
            referencedClassNames.formUnion(LeanSignatureClassRefsPlanner.authoritativeClassReferences(in: name))
        } else {
            referencedClassNames.insert(name)
        }
        let nameIndex = try utf8(name)
        return try single(7, nameIndex)
    }

    func member(_ tag: UInt8, owner: String, name: String, descriptor: String) throws -> UInt16 {
        let ownerIndex = try classInfo(owner)
        let nameIndex = try utf8(name)
        let descriptorIndex = try utf8(descriptor)
        let nameAndType = try pair(12, nameIndex, descriptorIndex)
        return try pair(tag, ownerIndex, nameAndType)
    }

    func methodType(_ descriptor: String) throws -> UInt16 {
        try single(16, utf8(descriptor))
    }

    func methodHandle(referenceKind: UInt8, referenceTag: UInt8, owner: String, name: String, descriptor: String) throws -> UInt16 {
        var entry = JVMBytes()
        entry.u1(15); entry.u1(referenceKind)
        entry.u2(try member(referenceTag, owner: owner, name: name, descriptor: descriptor))
        return try intern(entry)
    }

    func invokeDynamic(name: String, descriptor: String, samDescriptor: String, implementation: JVMFunctionReference, instantiatedDescriptor: String) throws -> UInt16 {
        let metafactoryDescriptor = "(Ljava/lang/invoke/MethodHandles$Lookup;Ljava/lang/String;Ljava/lang/invoke/MethodType;Ljava/lang/invoke/MethodType;Ljava/lang/invoke/MethodHandle;Ljava/lang/invoke/MethodType;)Ljava/lang/invoke/CallSite;"
        let bootstrapHandle = try methodHandle(
            referenceKind: 6,
            referenceTag: 10,
            owner: "java/lang/invoke/LambdaMetafactory",
            name: "metafactory",
            descriptor: metafactoryDescriptor
        )
        let implementationHandle = try methodHandle(
            referenceKind: 6,
            referenceTag: implementation.ownerIsInterface ? 11 : 10,
            owner: implementation.owner ?? "",
            name: implementation.name,
            descriptor: implementation.descriptor
        )
        let bootstrap = JVMBootstrapMethod(
            methodHandle: bootstrapHandle,
            arguments: [try methodType(samDescriptor), implementationHandle, try methodType(instantiatedDescriptor)]
        )
        let bootstrapIndex: UInt16
        if let existing = bootstrapIndices[bootstrap] {
            bootstrapIndex = existing
        } else {
            guard bootstrapMethods.count < Int(UInt16.max) else {
                throw JVMEmissionError.limit("JVM BootstrapMethods attribute exceeds 65535 entries.")
            }
            bootstrapIndex = UInt16(bootstrapMethods.count)
            bootstrapMethods.append(bootstrap)
            bootstrapIndices[bootstrap] = bootstrapIndex
        }
        let nameIndex = try utf8(name)
        let descriptorIndex = try utf8(descriptor)
        let nameAndType = try pair(12, nameIndex, descriptorIndex)
        return try pair(18, bootstrapIndex, nameAndType)
    }

    func bootstrapMethodsAttribute() throws -> (nameIndex: UInt16, data: Data)? {
        guard !bootstrapMethods.isEmpty else { return nil }
        guard bootstrapMethods.count <= Int(UInt16.max) else {
            throw JVMEmissionError.limit("JVM BootstrapMethods attribute exceeds 65535 entries.")
        }
        var bytes = JVMBytes()
        bytes.u2(UInt16(bootstrapMethods.count))
        for method in bootstrapMethods {
            guard method.arguments.count <= Int(UInt16.max) else {
                throw JVMEmissionError.limit("JVM bootstrap method exceeds 65535 arguments.")
            }
            bytes.u2(method.methodHandle); bytes.u2(UInt16(method.arguments.count))
            for argument in method.arguments { bytes.u2(argument) }
        }
        return (try utf8("BootstrapMethods"), bytes.data)
    }


    func constant(_ constant: JVMConstant) throws -> UInt16 {
        let input: (kind: LeanJVMConstantPool.EntryKind, bits: UInt64)
        switch constant {
        case .null: throw JVMEmissionError.limit("Null is an instruction, not a pool constant.")
        case let .int(value): input = (.int, UInt64(UInt32(bitPattern: value)))
        case let .float(value): input = (.float, UInt64(value.bitPattern))
        case let .long(value): input = (.long, UInt64(bitPattern: value))
        case let .double(value): input = (.double, value.bitPattern)
        case let .boolean(value): input = (.boolean, value ? 1 : 0)
        case let .string(value): input = (.string, UInt64(try utf8(value, kotlinLiteral: true)))
        }
        guard let bytes = LeanJVMConstantPool.encode(input.kind, bits: input.bits) else {
            throw JVMEmissionError.constantPoolPlannerUnavailable
        }
        return try intern(JVMBytes(data: bytes))
    }

    func write(to bytes: inout JVMBytes) {
        bytes.u2(UInt16(entries.count + 1))
        for entry in entries { bytes.data.append(entry) }
    }
}
