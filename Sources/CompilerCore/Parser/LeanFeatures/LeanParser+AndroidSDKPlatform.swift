enum AndroidSDKPlatformSelection {
    case empty
    case selected(Int)
    case requestedMissing(String, installed: [Int])
}

extension LeanParser {
    private static let androidSDKPlatformEntry = featureSymbol(
        "kswiftk_lean_parser_android_sdk_platform", as: WordPlan.self
    )

    static func androidSDKPlatformSelection(
        _ versions: [String], requested: String?
    ) -> AndroidSDKPlatformSelection? {
        guard let entry = androidSDKPlatformEntry else { return nil }
        let candidateCount = UInt64(versions.count)
        var input: [UInt64] = [requested == nil ? 0 : 1, candidateCount]
        for version in versions {
            let bytes = version.utf8
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.lazy.map(UInt64.init))
        }
        if let requested {
            input.append(contentsOf: requested.utf8.lazy.map(UInt64.init))
        }

        let capacity = max(2, versions.count + 1)
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written > 0, written <= UInt64(capacity) else { return nil }

        switch output[0] {
        case 0:
            guard written == 1, requested == nil, versions.isEmpty else { return nil }
            return .empty
        case 1:
            guard written == 2, output[1] < candidateCount else { return nil }
            return .selected(Int(output[1]))
        case 2:
            guard let requested, written == candidateCount + 1 else { return nil }
            let installed = output[1 ..< Int(written)]
            guard installed.allSatisfy({ $0 < candidateCount }) else { return nil }
            return .requestedMissing(requested, installed: installed.map(Int.init))
        default:
            return nil
        }
    }
}
