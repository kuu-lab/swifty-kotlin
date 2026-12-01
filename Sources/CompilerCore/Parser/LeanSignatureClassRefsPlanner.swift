import Foundation

public enum LeanSignatureClassRefsPlanner {
    public static func classReferences(in signature: String) -> Set<String>? {
        let bytes = Array(signature.utf8)
        var input: [UInt64] = [UInt64(bytes.count)]
        for byte in bytes {
            input.append(UInt64(byte))
        }
        guard bytes.count <= 2048 else { return nil }
        let angleCount = bytes.filter { $0 == UInt8(ascii: "<") }.count
        let capacity = (angleCount + 1) * bytes.count + bytes.count + 4
        guard let output = LeanParser.signatureClassRefs(input, outputCapacity: capacity),
              !output.isEmpty
        else { return nil }
        var references: Set<String> = []
        let refCount = Int(output[0])
        var index = 1
        for _ in 0 ..< refCount {
            guard index < output.count else { return nil }
            let nameLength = Int(output[index])
            index += 1
            guard nameLength >= 0, index + nameLength <= output.count else { return nil }
            let nameBytes = output[index ..< index + nameLength].map { UInt8(truncatingIfNeeded: $0) }
            guard let name = String(bytes: nameBytes, encoding: .utf8) else { return nil }
            if !name.isEmpty {
                references.insert(name)
            }
            index += nameLength
        }
        return references
    }

    public static func fallbackClassReferences(in signature: String) -> Set<String> {
        let characters = Array(signature)
        var references: Set<String> = []

        func parseType(at start: Int) -> Int {
            guard start < characters.count else { return start }
            switch characters[start] {
            case "[":
                return parseType(at: start + 1)
            case "T":
                var index = start + 1
                while index < characters.count, characters[index] != ";", characters[index] != ":" { index += 1 }
                return index < characters.count && characters[index] == ";" ? index + 1 : start + 1
            case "L":
                var index = start + 1
                var name = ""
                while index < characters.count {
                    switch characters[index] {
                    case ";":
                        if !name.isEmpty { references.insert(name) }
                        return index + 1
                    case "<":
                        if !name.isEmpty { references.insert(name) }
                        index += 1
                        while index < characters.count, characters[index] != ">" {
                            let next = parseType(at: index)
                            index = next > index ? next : index + 1
                        }
                        if index < characters.count { index += 1 }
                    case ".":
                        name += "$"
                        index += 1
                    default:
                        name.append(characters[index])
                        index += 1
                    }
                }
                if !name.isEmpty { references.insert(name) }
                return index
            case "+", "-":
                return parseType(at: start + 1)
            default:
                return start + 1
            }
        }

        var index = 0
        while index < characters.count {
            let next = parseType(at: index)
            index = next > index ? next : index + 1
        }
        return references
    }

    public static func authoritativeClassReferences(in signature: String) -> Set<String> {
        classReferences(in: signature) ?? fallbackClassReferences(in: signature)
    }
}
