import Foundation

extension LeanParser {
    private typealias XMLEntityDecodeCall = @convention(c) (
        UnsafePointer<UInt32>?, Int, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let xmlEntityDecodeEntry = featureSymbol(
        "kswiftk_lean_parser_xml_entity_decode", as: XMLEntityDecodeCall.self
    )

    enum XMLEntityDecision: Equatable {
        case success(scalar: UInt32, next: Int)
        case missingSemicolon(next: Int)
        case unknownEntity(next: Int)
        case notEntity
    }

    static func decodeXMLEntity(_ scalars: [UInt32], start: Int = 0) -> XMLEntityDecision? {
        scalars.withUnsafeBufferPointer { decodeXMLEntity($0, start: start) }
    }

    static func decodeXMLEntity(_ scalars: UnsafeBufferPointer<UInt32>, start: Int) -> XMLEntityDecision? {
        guard let call = xmlEntityDecodeEntry,
              start >= 0, start <= scalars.count else { return nil }
        var output = Array(repeating: UInt64.max, count: 3)
        let written = output.withUnsafeMutableBufferPointer { outputBuffer in
            call(scalars.baseAddress, scalars.count, start, outputBuffer.baseAddress!, outputBuffer.count)
        }
        guard written == 3,
              output[0] <= 3,
              output[1] <= UInt64(UInt32.max),
              output[2] <= UInt64(Int.max)
        else { return nil }
        let next = Int(output[2])
        switch output[0] {
        case 0:
            return .success(scalar: UInt32(output[1]), next: next)
        case 1:
            return .missingSemicolon(next: next)
        case 2:
            return .unknownEntity(next: next)
        default:
            return .notEntity
        }
    }
}
