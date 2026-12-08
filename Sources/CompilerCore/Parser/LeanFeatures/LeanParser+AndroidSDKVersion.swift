enum AndroidBuildToolsPlan {
    case useRequested(String)
    case missingRequested(String, installed: [Int])
    case probe([Int], fallback: Int)
    case empty
}

extension LeanParser {
    private static func androidSDKVersionDecision(operation: UInt64, _ lhs: String, _ rhs: String) -> Bool? {
        let leftBytes = Array(lhs.utf8)
        let rightBytes = Array(rhs.utf8)
        var input: [UInt64] = [operation, UInt64(leftBytes.count), UInt64(rightBytes.count)]
        input.append(contentsOf: leftBytes.map(UInt64.init))
        input.append(contentsOf: rightBytes.map(UInt64.init))
        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.result <= 1 else { return nil }
        return result.result == 1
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

        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: versions.count + 8
        ), result.valid != 0 else { return nil }
        let output = result.output
        guard let tag = output.first else { return nil }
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
        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.result <= UInt64(Int.max) else { return nil }
        return Int(result.result)
    }
}
