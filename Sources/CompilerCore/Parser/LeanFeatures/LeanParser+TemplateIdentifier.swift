import Foundation

extension LeanParser {
    private typealias ClassifyTemplateScalar = @convention(c) (UnsafePointer<UInt8>, Int) -> UInt32
    private typealias ScanTemplateIdentifier = @convention(c) (
        UnsafePointer<UInt8>, Int, UInt8, ClassifyTemplateScalar
    ) -> UInt

    private static let scanTemplateIdentifier = featureSymbol(
        "kswiftk_lean_parser_template_identifier", as: ScanTemplateIdentifier.self
    )

    enum TemplateIdentifierScan: UInt8 {
        case name = 0
        case startScalar = 1
        case continuationScalar = 2
    }

    private static let classifyTemplateScalar: ClassifyTemplateScalar = { bytes, count in
        let prefix = UnsafeBufferPointer(start: bytes, count: min(4, count))
        guard let scalar = String(decoding: prefix, as: UTF8.self).unicodeScalars.first else { return 0 }
        let properties = scalar.properties
        let startFlag: UInt32 = properties.isIDStart ? 1 << 21 : 0
        let continuationFlag: UInt32 = properties.isIDContinue ? 1 << 22 : 0
        return scalar.value | startFlag | continuationFlag
    }

    static func templateIdentifierWidth(in bytes: Data, at start: Int, mode: TemplateIdentifierScan) -> Int? {
        guard let scanTemplateIdentifier else { return nil }
        guard bytes.indices.contains(start) else { return 0 }
        return bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let index = start - bytes.startIndex
            let remaining = buffer.count - index
            let width = scanTemplateIdentifier(
                buffer.bindMemory(to: UInt8.self).baseAddress! + index, remaining, mode.rawValue, classifyTemplateScalar
            )
            guard width <= UInt(remaining) else { return nil }
            return Int(width)
        }
    }
}
