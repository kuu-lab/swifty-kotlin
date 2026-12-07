import Foundation

extension LeanParser {
    private typealias FileSHA256 = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>
    ) -> Int32

    private static let fileSHA256Entry = featureSymbol("kswiftk_lean_file_sha256", as: FileSHA256.self)

    static func fileSHA256(_ data: Data) -> [UInt8] {
        guard let fileSHA256 = fileSHA256Entry else {
            preconditionFailure("Lean file SHA-256 is unavailable")
        }
        var digest = [UInt8](repeating: 0, count: 32)
        let success = data.withUnsafeBytes { input in
            fileSHA256(input.bindMemory(to: UInt8.self).baseAddress, input.count, &digest)
        }
        precondition(success == 1, "Lean could not compute the file SHA-256 digest")
        return digest
    }
}
