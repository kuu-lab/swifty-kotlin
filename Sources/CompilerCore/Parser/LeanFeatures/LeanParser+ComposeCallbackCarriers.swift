import Foundation

extension LeanParser {
    private typealias MatchComposeCallbackCarriers = @convention(c) (
        UnsafePointer<UInt8>, UnsafePointer<Int>, Int, UnsafePointer<UInt>, Int, Int
    ) -> Int32

    private static let matchComposeCallbackCarriers = featureSymbol(
        "kswiftk_lean_parser_matches_compose_callback_carriers", as: MatchComposeCallbackCarriers.self
    )

    static func matchesComposeCallbackCarriers(
        physical: [JVMValueType], logical: [JVMValueType], callbacks: Set<Int>, leadingParameterCount: Int
    ) -> Bool {
        guard physical.count == logical.count, !physical.isEmpty, !callbacks.isEmpty else { return false }
        let match = requireLeanResult(matchComposeCallbackCarriers)
        var bytes: [UInt8] = []
        var offsets = [0]
        for parameter in physical + logical {
            // Preserve Swift String equality for canonically equivalent descriptor spellings.
            bytes.append(contentsOf: parameter.descriptor.precomposedStringWithCanonicalMapping.utf8)
            offsets.append(bytes.count)
        }
        let indices = callbacks.map { UInt(bitPattern: $0) }
        let result = bytes.withUnsafeBufferPointer { bytes in
            offsets.withUnsafeBufferPointer { offsets in
                indices.withUnsafeBufferPointer { indices in
                    match(bytes.baseAddress!, offsets.baseAddress!, offsets.count - 1,
                          indices.baseAddress!, indices.count, leadingParameterCount)
                }
            }
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean did not return a valid Compose callback carrier match.")
        }
    }
}
