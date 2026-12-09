import Foundation

public enum LeanSignatureClassRefsPlanner {
    public static func classReferences(in signature: String) -> Set<String>? {
        let bytes = Array(signature.utf8)
        var input: [UInt64] = [UInt64(bytes.count)]
        for byte in bytes {
            input.append(UInt64(byte))
        }
        // Nested generic signatures can repeat outer name segments in each
        // emitted nested-class reference. Bound that duplication by the maximum
        // generic nesting depth; one length word is needed per possible `Lx;`
        // reference, plus the output-count header.
        var depth = 0
        var maxDepth = 0
        for byte in bytes {
            if byte == UInt8(ascii: "<") {
                depth += 1
                maxDepth = max(maxDepth, depth)
            } else if byte == UInt8(ascii: ">") {
                depth = max(0, depth - 1)
            }
        }
        let outputCapacity = 2 + bytes.count * (maxDepth + 1) + bytes.count / 3
        guard let output = LeanParser.signatureClassRefs(input, outputCapacity: outputCapacity),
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
