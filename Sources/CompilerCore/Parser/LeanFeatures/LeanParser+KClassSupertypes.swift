import Foundation

extension LeanParser {
    private typealias KClassSupertypes = @convention(c) (
        UInt8, UnsafePointer<UInt8>, UnsafePointer<Int>, UnsafePointer<UInt8>?, Int,
        UnsafeMutablePointer<UInt8>, Int
    ) -> Int

    private static let kclassSupertypesEntry = featureSymbol(
        "kswiftk_lean_parser_kclass_supertypes", as: KClassSupertypes.self
    )

    static func kclassSupertypesJoined(
        kind: SymbolKind,
        qualifiedName: String,
        simpleName: String,
        entries: [(display: String, isClass: Bool)]
    ) -> String? {
        let entry = requireLeanResult(kclassSupertypesEntry)
        let kindTag: UInt8 = switch kind {
        case .enumClass: 1
        case .annotationClass: 2
        case .interface: 3
        default: 0
        }
        var bytes: [UInt8] = []
        var lengths: [Int] = []
        func append(_ string: String) {
            lengths.append(string.utf8.count)
            bytes.append(contentsOf: string.utf8)
        }

        append(qualifiedName)
        append(simpleName)
        let enumPrefixLength = "kotlin.Enum".count
        for (display, _) in entries {
            append(display)
            // Lean strings compare code points. Supply Swift's canonical equality
            // key and a prefix ending at a Swift grapheme boundary.
            append(display.precomposedStringWithCanonicalMapping)
            append(kind == .enumClass ? String(display.prefix(enumPrefixLength)) : "")
        }
        bytes.append(0)

        let classFlags: [UInt8] = entries.map { $0.isClass ? 1 : 0 }
        let implicitCapacity = max(
            "kotlin.Annotation|kotlin.Any".utf8.count,
            "kotlin.Enum<>|".utf8.count + max(qualifiedName.utf8.count, simpleName.utf8.count)
        )
        let outputCapacity = implicitCapacity + entries.reduce(0) { $0 + $1.display.utf8.count + 1 }
        var output = [UInt8](repeating: 0, count: outputCapacity)
        let written = entry(kindTag, bytes, lengths, classFlags, classFlags.count, &output, outputCapacity)
        precondition(written >= 0 && written <= outputCapacity, "Invalid Lean KClass supertype output length")
        return written == 0 ? nil : String(decoding: output.prefix(written), as: UTF8.self)
    }
}
