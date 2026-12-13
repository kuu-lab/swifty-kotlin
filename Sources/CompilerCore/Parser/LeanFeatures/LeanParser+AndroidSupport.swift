import Foundation

package enum AndroidResourceInputSelection: UInt8 {
    case none = 0
    case base = 1
    case overlay = 2
}

package struct AndroidResourceOverlayPlan: Equatable {
    package let resourceInputOrder: [Int]
    package let extraPackageIndices: [Int]
    package let appResourceInput: AndroidResourceInputSelection
    package let generatesR: Bool
}

/// Runs the typed Lean overlay planner. Package strings cross the boundary as
/// canonical UTF-8 comparison keys; Lean returns original resource-library
/// positions so the emitted `--extra-packages` value keeps the manifest's
/// spelling while ordering and deduplication remain in Lean.
package func androidResourceOverlayPlanWithLean(
    resourcePackages: [String?],
    appPackage: String,
    hasAppResources: Bool
) -> AndroidResourceOverlayPlan {
    func bytes(for package: String) -> [UInt8] {
        Array(package.precomposedStringWithCanonicalMapping.utf8)
    }

    var words: [UInt64] = [UInt64(resourcePackages.count)]
    for package in resourcePackages {
        guard let package else {
            words.append(0)
            words.append(0)
            continue
        }
        let packageBytes = bytes(for: package)
        words.append(1)
        words.append(UInt64(packageBytes.count))
        words.append(contentsOf: packageBytes.map(UInt64.init))
    }
    let appBytes = bytes(for: appPackage)
    words.append(UInt64(appBytes.count))
    words.append(contentsOf: appBytes.map(UInt64.init))

    let result = requireLeanResult(LeanParser.runScan(
        AndroidResourceOverlayInput(words: words, hasAppResources: hasAppResources)
    ))
    precondition(result.valid, "Invalid Lean Android resource overlay input")
    precondition(result.appResourceInput <= AndroidResourceInputSelection.overlay.rawValue)
    let inputCount = Int(result.inputCount)
    let extraPackageCount = Int(result.extraPackageCount)
    precondition(
        result.selections.count == inputCount + extraPackageCount,
        "Malformed Lean Android resource overlay selection"
    )
    let selections = result.selections.map(Int.init)
    return AndroidResourceOverlayPlan(
        resourceInputOrder: Array(selections.prefix(inputCount)),
        extraPackageIndices: Array(selections.dropFirst(inputCount)),
        appResourceInput: AndroidResourceInputSelection(rawValue: result.appResourceInput) ?? .none,
        generatesR: result.generatesR
    )
}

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

extension LeanParser {
    private static let androidXMLAttributeOrderEntry = featureSymbol(
        "kswiftk_lean_parser_android_xml_attribute_order", as: WordPlan.self
    )

    static func androidXMLAttributeOrder(_ attributes: [(String, String)]) -> [(String, String)]? {
        guard attributes.count > 1 else { return attributes }
        guard let order = androidXMLAttributeOrderEntry else { return nil }

        let nameOrder = attributes.sorted { $0.0 < $1.0 }
        var input: [UInt64] = []
        for (name, _) in nameOrder {
            // Send one word per Swift Character so a combining mark can invalidate the xmlns prefix.
            // One character beyond android:name distinguishes an exact match from a longer name.
            let prefix = name.prefix(13)
            input.append(UInt64(prefix.count))
            input.append(contentsOf: prefix.lazy.map { UInt64($0.asciiValue ?? 0) })
        }
        var output = [UInt64](repeating: UInt64.max, count: attributes.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return order(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written == output.count, output.allSatisfy({ $0 < nameOrder.count }) else { return nil }
        return output.map { nameOrder[Int($0)] }
    }
}

extension LeanParser {
    private typealias AndroidXMLEscape = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let androidXMLEscapeEntry = featureSymbol(
        "kswiftk_lean_parser_android_xml_escape", as: AndroidXMLEscape.self
    )

    static func escapeAndroidXML(_ value: String) -> String? {
        guard let escape = androidXMLEscapeEntry else { return nil }
        var value = value
        return value.withUTF8 { bytes in
            var count = 0
            guard let escaped = escape(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(escaped) }
            return String(bytes: UnsafeBufferPointer(start: escaped, count: count), encoding: .utf8)
        }
    }
}

extension LeanParser {
    /// Serializes one flattened Android XML event stream through the generated
    /// Lean scan binding. The packed result is `[byteCount] + byte words`.
    static func androidXMLSerializedDocument(events bytes: [UInt8], capacityBoost: Int) -> String? {
        guard let result = runScan(
            AndroidXMLSerializationInput(bytes: bytes),
            capacityBoost: capacityBoost
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max) else {
            return nil
        }
        let byteCount = Int(byteCountWord)
        guard byteCount > 0, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return String(decoding: output, as: UTF8.self)
    }
}
