import Foundation

public enum LeanSignatureClassRefsPlanner {
    public static func classReferences(in signature: String) -> Set<String>? {
        let bytes = Array(signature.utf8)
        var input: [UInt64] = [UInt64(bytes.count)]
        for byte in bytes {
            input.append(UInt64(byte))
        }
        // Nested signatures can emit the same outer name once per nesting level,
        // so the flattened output is only bounded by bytes.count^2, not bytes.count.
        // Retry with geometric growth and finish with the exact quadratic bound.
        var capacity = bytes.count + 1
        var output: [UInt64]?
        for attempt in 0 ..< 3 {
            output = LeanParser.signatureClassRefs(input, outputCapacity: capacity)
            if output != nil { break }
            if attempt == 0 {
                capacity = bytes.count * 32 + 64
            } else {
                capacity = bytes.count < 30_000 ? bytes.count * bytes.count + 16 : .max / 4
            }
        }
        guard let output,
              let header = output.first, let refCount = Int(exactly: header), refCount < output.count
        else { return nil }
        var references: Set<String> = []
        var index = 1
        for _ in 0 ..< refCount {
            guard index < output.count else { return nil }
            guard let nameLength = Int(exactly: output[index]) else { return nil }
            index += 1
            guard nameLength <= output.count - index else { return nil }
            let nameBytes = output[index ..< index + nameLength].map { UInt8(truncatingIfNeeded: $0) }
            guard let name = String(bytes: nameBytes, encoding: .utf8) else { return nil }
            if !name.isEmpty {
                references.insert(name)
            }
            index += nameLength
        }
        return index == output.count ? references : nil
    }

    public static func authoritativeClassReferences(in signature: String) -> Set<String> {
        requireLeanResult(classReferences(in: signature))
    }
}
