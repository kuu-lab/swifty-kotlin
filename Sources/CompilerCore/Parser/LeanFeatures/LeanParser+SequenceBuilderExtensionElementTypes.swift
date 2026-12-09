import Foundation

extension LeanParser {
    private static let sequenceBuilderExtensionElementTypesEntry = featureSymbol(
        "kswiftk_lean_parser_sequence_builder_extension_element_types",
        as: SequenceBuilderExtensionElementTypes.self
    )

    private typealias SequenceBuilderExtensionElementTypes = @convention(c) (
        UInt64,
        UnsafePointer<UInt64>?,
        Int,
        UnsafeMutablePointer<UInt64>?,
        Int
    ) -> Int

    static func sequenceBuilderExtensionElementTypes(
        builderReceiver: SymbolID,
        events: [UInt64]
    ) -> [TypeID]? {
        guard let entry = sequenceBuilderExtensionElementTypesEntry else { return nil }
        var output = [UInt64](repeating: 0, count: events.count)
        let written = events.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { destination in
                entry(
                    UInt64(UInt32(bitPattern: builderReceiver.rawValue)),
                    input.baseAddress,
                    input.count,
                    destination.baseAddress,
                    destination.count
                )
            }
        }
        guard written >= 0, written <= output.count else { return nil }
        return output.prefix(written).map {
            TypeID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: $0)))
        }
    }
}
