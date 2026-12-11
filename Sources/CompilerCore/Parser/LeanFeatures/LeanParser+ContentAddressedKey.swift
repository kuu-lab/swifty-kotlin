import Foundation

extension LeanParser {
    private typealias EmitKeyMaterial = @convention(c) (
        UnsafeMutableRawPointer, UnsafePointer<UInt8>, Int
    ) -> Void

    private typealias EncodeKeyMaterial = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafePointer<Int>?, Int, UnsafeMutableRawPointer, EmitKeyMaterial
    ) -> Int32

    private static let encodeKeyMaterial = featureSymbol(
        "kswiftk_lean_parser_content_addressed_key_material", as: EncodeKeyMaterial.self
    )

    static func contentAddressedKeyMaterial(_ parts: [String]) -> Data {
        let encode = requireLeanResult(encodeKeyMaterial)
        var input: [UInt8] = []
        var offsets = [0]
        offsets.reserveCapacity(parts.count + 1)
        for var part in parts {
            part.withUTF8 { input.append(contentsOf: $0) }
            offsets.append(input.count)
        }

        var material = Data()
        let success = withUnsafeMutablePointer(to: &material) { output in
            input.withUnsafeBufferPointer { bytes in
                offsets.withUnsafeBufferPointer { boundaries in
                    encode(bytes.baseAddress, bytes.count, boundaries.baseAddress, boundaries.count, output) {
                        context, contents, count in
                        context.assumingMemoryBound(to: Data.self).pointee = Data(bytes: contents, count: count)
                    }
                }
            }
        }
        precondition(success == 1, "Lean could not encode content-addressed key material")
        return material
    }
}
