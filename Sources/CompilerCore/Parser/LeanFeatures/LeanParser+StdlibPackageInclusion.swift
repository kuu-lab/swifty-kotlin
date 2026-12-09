import Foundation

extension LeanParser {
    static func stdlibPackageInclusions(
        profile: UInt8,
        exactExcluded: [String],
        prefixExcluded: [String],
        packages: [String]
    ) -> [Bool]? {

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
        guard let result = runScan(
            StdlibPackageInclusionInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.output.count == outputCapacity,
           result.output[0] == UInt64(packages.count) else { return nil }
        return result.output[1...].map { $0 != 0 }
    }
}
