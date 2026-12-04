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
        guard let entry = stdlibPackageInclusionEntry else { return nil }

        func appendString(_ string: String, to input: inout [UInt64]) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var input: [UInt64] = [UInt64(profile), UInt64(exactExcluded.count)]
        for package in exactExcluded { appendString(package, to: &input) }
        input.append(UInt64(prefixExcluded.count))
        for prefix in prefixExcluded { appendString(prefix, to: &input) }
        input.append(UInt64(packages.count))
        for package in packages { appendString(package, to: &input) }

        let outputCapacity = packages.count + 1
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount == UInt64(outputCapacity), output[0] == UInt64(packages.count) else { return nil }
        return output[1...].map { $0 != 0 }
    }
}
