enum AndroidBuildToolsPlan {
    case useRequested(String)
    case missingRequested(String, installed: [Int])
    case probe([Int], fallback: Int)
    case empty
}

extension LeanParser {
    private static let androidSDKVersionEntry = featureSymbol(
        "kswiftk_lean_parser_android_sdk_version", as: WordPlan.self
    )

    private static func androidSDKVersionWords(_ input: [UInt64], capacity: Int) -> ArraySlice<UInt64>? {
        guard let entry = androidSDKVersionEntry else { return nil }
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written <= UInt64(capacity) else { return nil }
        return output.prefix(Int(written))
    }

    private static func androidSDKVersionDecision(operation: UInt64, _ lhs: String, _ rhs: String) -> Bool? {
        let leftBytes = lhs.utf8
        let rightBytes = rhs.utf8
        var input: [UInt64] = [operation, UInt64(leftBytes.count), UInt64(rightBytes.count)]
        input.append(contentsOf: leftBytes.lazy.map(UInt64.init))
        input.append(contentsOf: rightBytes.lazy.map(UInt64.init))
        guard let output = androidSDKVersionWords(input, capacity: 1),
              let decision = output.first, decision <= 1
        else { return nil }
        return decision == 1
    }

    static func androidSDKPlatformVersionMatches(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 0, lhs, rhs)
    }

    static func androidSDKVersionAscending(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 1, lhs, rhs)
    }

    static func androidBuildToolsPlan(_ versions: [String], requested: String?) -> AndroidBuildToolsPlan? {
        var input: [UInt64] = [2, requested == nil ? 0 : 1, UInt64(versions.count)]
        for version in versions {
            let bytes = version.utf8
            // Swift String equality includes canonically equivalent Unicode spellings.
            input.append(version == requested ? 1 : 0)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.lazy.map(UInt64.init))
        }

        guard let output = androidSDKVersionWords(input, capacity: versions.count + 2),
              let tag = output.first
        else { return nil }
        let payload = output.dropFirst()
        guard payload.allSatisfy({ $0 < UInt64(versions.count) }) else { return nil }

        switch tag {
        case 0:
            guard let requested, payload.isEmpty else { return nil }
            return .useRequested(requested)
        case 1:
            guard let requested, payload.count == versions.count else { return nil }
            return .missingRequested(requested, installed: payload.map(Int.init))
        case 2:
            guard requested == nil, let fallback = payload.first,
                  payload.count - 1 == versions.count, versions.count > 0
            else { return nil }
            return .probe(payload.dropFirst().map(Int.init), fallback: Int(fallback))
        case 3:
            guard requested == nil, versions.isEmpty, payload.isEmpty else { return nil }
            return .empty
        default:
            return nil
        }
    }

    static func androidBuildToolsSelection(executable: Int?, fallback: Int) -> Int? {
        let input: [UInt64] = [3, executable.map(UInt64.init) ?? UInt64.max, UInt64(fallback)]
        guard let output = androidSDKVersionWords(input, capacity: 1),
              let selected = output.first, selected <= UInt64(Int.max)
        else { return nil }
        return Int(selected)
    }
}
