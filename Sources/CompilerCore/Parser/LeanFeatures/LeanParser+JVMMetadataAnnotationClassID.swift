import Foundation

package enum JVMMetadataAnnotationClassIDUse: UInt8 {
    case annotation
    case enumEntry
    case classLiteral
}

package enum LeanJVMMetadataAnnotationClassID {
    case resolved(name: String, dimensions: Int)
    case unsupportedDescriptor
    case invalidAnnotationDescriptor
    case invalidEnumDescriptor

    package static func resolve(
        _ descriptor: String, use: JVMMetadataAnnotationClassIDUse
    ) -> Self {
        requireLeanResult(LeanParser.jvmMetadataAnnotationClassID(descriptor, use: use))
    }
}

extension LeanParser {
    fileprivate static func jvmMetadataAnnotationClassID(
        _ descriptor: String, use: JVMMetadataAnnotationClassIDUse
    ) -> LeanJVMMetadataAnnotationClassID? {
        var bytes = Array(descriptor.utf8)
        let descriptorSize = bytes.count
        // The metadata encoder recognizes syntax only at whole Character boundaries.
        // A second byte view masks multi-byte graphemes while preserving their original UTF-8.
        if bytes.contains(where: { $0 >= 0x80 }) {
            for character in descriptor {
                let utf8 = character.utf8
                if utf8.count == 1 {
                    bytes.append(contentsOf: utf8)
                } else {
                    bytes.append(contentsOf: repeatElement(0, count: utf8.count))
                }
            }
        }

        guard let result = runScan(
            JVMMetadataAnnotationClassIDInput(bytes: bytes, descriptorSize: UInt64(descriptorSize), use: use.rawValue),
            capacityBoost: max(descriptorSize, "kotlin/Boolean".utf8.count) + 2
        ) else { return nil }

        switch result.status {
        case 0:
            let nameBytes = result.name.compactMap { UInt8(exactly: $0) }
            guard nameBytes.count == result.name.count,
                  let name = String(bytes: nameBytes, encoding: .utf8),
                  let dimensions = Int(exactly: result.dimensions)
            else { return nil }
            return .resolved(name: name, dimensions: dimensions)
        case 1: return .unsupportedDescriptor
        case 2: return .invalidAnnotationDescriptor
        case 3: return .invalidEnumDescriptor
        default: return nil
        }
    }
}
