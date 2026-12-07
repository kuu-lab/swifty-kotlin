import Foundation

extension LeanParser {
    private typealias CASEntryHeaderScan = @convention(c) (UnsafePointer<UInt8>?, Int) -> Int
    private typealias CASDigestMatch = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int) -> Int32
    private typealias CASEncodeHeader = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let casScanHeader = featureSymbol("kswiftk_lean_cas_scan_header", as: CASEntryHeaderScan.self)
    private static let casDigestMatches = featureSymbol("kswiftk_lean_cas_digest_matches", as: CASDigestMatch.self)
    private static let casEncodeHeader = featureSymbol("kswiftk_lean_cas_encode_header", as: CASEncodeHeader.self)

    static func contentAddressedPayload(_ entry: Data) -> Data? {
        guard let scan = casScanHeader, let matches = casDigestMatches else {
            preconditionFailure("Lean content-addressed header validation is unavailable")
        }
        return entry.withUnsafeBytes { rawEntry in
            let entryBytes = rawEntry.bindMemory(to: UInt8.self)
            let offset = scan(entryBytes.baseAddress, entryBytes.count)
            precondition((0 ... entryBytes.count).contains(offset), "Invalid Lean content-addressed payload offset")
            guard offset > 0 else { return nil }

            let payload = Data(entry.dropFirst(offset))
            let digest = Array(FileFingerprint.sha256Hex(payload).utf8)
            let result = digest.withUnsafeBufferPointer {
                matches(entryBytes.baseAddress, offset, $0.baseAddress, $0.count)
            }
            precondition(result == 0 || result == 1, "Invalid Lean content-addressed digest result")
            return result == 1 ? payload : nil
        }
    }

    static func contentAddressedHeader(for payload: Data) -> Data? {
        guard let encode = casEncodeHeader else {
            preconditionFailure("Lean content-addressed header encoding is unavailable")
        }
        let digest = Array(FileFingerprint.sha256Hex(payload).utf8)
        var count = 0
        guard let header = digest.withUnsafeBufferPointer({ encode($0.baseAddress, $0.count, &count) }) else {
            return nil
        }
        return Data(bytesNoCopy: header, count: count, deallocator: .free)
    }
}
