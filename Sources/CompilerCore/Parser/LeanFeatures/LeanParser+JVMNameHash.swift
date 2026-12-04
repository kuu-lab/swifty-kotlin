import Foundation

extension LeanParser {
    private typealias JVMNameHashPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let jvmNameHashEntry = featureSymbol("kswiftk_lean_parser_jvm_name_hash", as: JVMNameHashPlan.self)

    /// Runs the Lean MD5/Base64url suffix calculation over UTF-8 input bytes.
    static func jvmNameHashSuffix(utf8Bytes: [UInt8]) -> String? {
        guard let entry = jvmNameHashEntry else { return nil }
        var input: [UInt64] = [UInt64(utf8Bytes.count)]
        input.reserveCapacity(1 + utf8Bytes.count)
        input.append(contentsOf: utf8Bytes.map(UInt64.init))
        var output = Array(repeating: UInt64.max, count: 8)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount == 8, output[0] == 7 else { return nil }
        let bytes = output[1...].map { UInt8(truncatingIfNeeded: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
