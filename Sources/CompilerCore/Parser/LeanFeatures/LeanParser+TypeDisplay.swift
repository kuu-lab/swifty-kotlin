import Foundation

extension LeanParser {
    private typealias TypeDisplay = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let typeDisplayEntry = featureSymbol("kswiftk_lean_type_display", as: TypeDisplay.self)

    static func renderTypeDisplay(nodes: [UInt64], names: [UInt8]) -> String {
        let render = requireLeanResult(typeDisplayEntry)
        return nodes.withUnsafeBufferPointer { nodes in
            names.withUnsafeBufferPointer { names in
                var size = 0
                let output = requireLeanResult(render(nodes.baseAddress, nodes.count, names.baseAddress, names.count, &size))
                defer { free(output) }
                return String(decoding: UnsafeBufferPointer(start: output, count: size), as: UTF8.self)
            }
        }
    }
}
