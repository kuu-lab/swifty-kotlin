import Foundation

extension LeanParser {
    private typealias StdlibPackageInclusionPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let stdlibPackageInclusionEntry = featureSymbol("kswiftk_lean_parser_stdlib_package_inclusion", as: StdlibPackageInclusionPlan.self)

    /// Returns package inclusion decisions in input order.
    /// `profile` is `0` for full and nonzero for minimal.
    static func stdlibPackageInclusions(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String],
        packages: [String]
    ) -> [Bool]? {
        var input = stdlibPackageConfiguration(
            profile: profile, exactExcluded: exactExcluded, prefixExcluded: prefixExcluded
        )
        input.append(0)
        input.append(UInt64(packages.count))
        for package in packages {
            appendStdlibPackageString(package, to: &input)
        }
        let capacity = packages.count + 1
        guard let output = runStdlibPackageInclusion(input, capacity: capacity),
              output.count == capacity, output.first == UInt64(packages.count)
        else { return nil }
        return output.dropFirst().map { $0 != 0 }
    }

    static func stdlibSourcePackage(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String],
        contents: Data
    ) -> (package: String, includes: Bool)? {
        var input = stdlibPackageConfiguration(
            profile: profile, exactExcluded: exactExcluded, prefixExcluded: prefixExcluded
        )
        input.append(1)
        let sourceStart = input.count
        let text = String(data: contents, encoding: .utf8) ?? ""
        input.append(contentsOf: text.utf8.map(UInt64.init))
        if text.utf8.contains(where: { $0 >= 0x80 }) {
            // Preserve Character boundaries for ASCII markers followed by a combining scalar.
            var offset = sourceStart
            for character in text {
                let byteCount = character.utf8.count
                if byteCount > 1, (0x20 ..< 0x7F).contains(input[offset]) {
                    input[offset] |= 0x100
                }
                offset += byteCount
            }
        }
        let capacity = input.count - sourceStart + 1
        guard let output = runStdlibPackageInclusion(input, capacity: capacity),
              let included = output.first, included <= 1,
              output.dropFirst().allSatisfy({ $0 <= 0xFF })
        else { return nil }
        let bytes = output.dropFirst().map(UInt8.init)
        let package = String(decoding: bytes, as: UTF8.self)
        guard package.utf8.elementsEqual(bytes) else { return nil }
        return (package, included == 1)
    }

    private static func appendStdlibPackageString(_ string: String, to input: inout [UInt64]) {
        input.append(UInt64(string.utf8.count))
        input.append(contentsOf: string.utf8.map(UInt64.init))
    }

    private static func stdlibPackageConfiguration(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String]
    ) -> [UInt64] {
        var input: [UInt64] = [UInt64(profile), UInt64(exactExcluded.count)]
        for package in exactExcluded { appendStdlibPackageString(package, to: &input) }
        input.append(UInt64(prefixExcluded.count))
        for prefix in prefixExcluded { appendStdlibPackageString(prefix, to: &input) }
        return input
    }

    private static func runStdlibPackageInclusion(_ input: [UInt64], capacity: Int) -> ArraySlice<UInt64>? {
        guard let entry = stdlibPackageInclusionEntry else { return nil }
        var output = Array(repeating: UInt64.max, count: capacity)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount <= UInt64(capacity) else { return nil }
        return output.prefix(Int(wordCount))
    }
}
