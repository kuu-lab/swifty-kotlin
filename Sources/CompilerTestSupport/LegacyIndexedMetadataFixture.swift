@testable import CompilerCore
import Foundation

// Historical v2 indexed metadata is a compatibility fixture format, not a
// current library producer. Keep the original writer bytes for reader tests.
extension MetadataEncoder {
    package func serializeIndexed(_ records: [MetadataRecord]) -> String {
        let legacyLines = serialize(records)
            .split(whereSeparator: \.isNewline)
            .dropFirst()
            .map(String.init)

        var body = Data()
        var indexLines: [String] = []
        indexLines.reserveCapacity(records.count)
        for (record, legacyLine) in zip(records, legacyLines) {
            let bodyLine = Data((legacyLine + "\n").utf8)
            let offset = body.count
            body.append(bodyLine)
            indexLines.append(
                "\(offset)\t\(bodyLine.count)\t\(serializeIndexRecordLine(record))"
            )
        }

        let prefix = "kklib-metadata-v2\nrecords=\(records.count)\nindex\n"
            + indexLines.joined(separator: "\n")
            + "\nbody\n"
        var result = Data(prefix.utf8)
        result.append(body)
        return String(decoding: result, as: UTF8.self)
    }

    private func serializeIndexRecordLine(_ record: MetadataRecord) -> String {
        var fields: [String] = [
            "\(record.kind)",
            record.mangledName,
            "fq=\(record.fqName)",
            "schema=v1",
        ]
        // Imported visibility checks run on the compact index record before
        // any body is decoded, so the index must carry it too.
        if record.visibility != .public {
            let encoded: String = switch record.visibility {
            case .public: "public"
            case .private: "private"
            case .internal: "internal"
            case .protected: "protected"
            }
            fields.append("visibility=\(encoded)")
        }
        if record.isMemberExtension { fields.append("memberExtension=1") }
        if record.kind == .function || record.kind == .constructor {
            fields.append("arity=\(record.arity)")
            fields.append("suspend=\(record.isSuspend ? 1 : 0)")
            fields.append("inline=\(record.isInline ? 1 : 0)")
            fields.append("operator=\(record.isOperator ? 1 : 0)")
            fields.append("infix=\(record.isInfix ? 1 : 0)")
            if record.isOverride { fields.append("override=1") }
            // The evidence is consumed with the callable signature; old
            // compact readers may ignore this keyed body field.
            if record.kind == .function, record.callableBodyOrigin != .unknown {
                fields.append("callableBodyOrigin=\(record.callableBodyOrigin.rawValue)")
            }
            if record.kind == .constructor, record.constructorVisibilityInherited {
                fields.append("constructorVisibilityInherited=1")
            }
            if let linkName = record.defaultStubExternalLinkName, !linkName.isEmpty {
                fields.append("defaultLink=\(linkName)")
            }
        }
        if let linkName = record.externalLinkName, !linkName.isEmpty {
            fields.append("link=\(linkName)")
        }
        if let receiverOwnerFQName = record.receiverOwnerFQName, !receiverOwnerFQName.isEmpty {
            fields.append("receiverFq=\(receiverOwnerFQName)")
        }
        if record.kind == .property || record.kind == .field {
            if let receiver = record.propertyReceiverTypeSignature {
                fields.append("recv=\(receiver)")
            }
            if let getterLink = record.propertyGetterExternalLinkName, !getterLink.isEmpty {
                fields.append("getterLink=\(getterLink)")
            }
            if record.isMutable { fields.append("mutable=1") }
            if let visibility = record.propertySetterVisibility {
                fields.append("setterVisibility=\(visibility)")
            }
        }
        if Self.nominalKinds.contains(record.kind),
           let typeParamsSig = record.nominalTypeParametersSignature
        {
            fields.append("typeParamsSig=\(typeParamsSig)")
        }
        if Self.nominalKinds.contains(record.kind),
           let companionFQName = record.companionObjectFQName,
           !companionFQName.isEmpty
        {
            fields.append("companionFq=\(companionFQName)")
        }
        if Self.nominalKinds.contains(record.kind) {
            // A completeness marker distinguishes no initializer from an old
            // index that left these links in the declaration body only.
            fields.append("initIndex=1")
            if let link = record.objectInitializerLinkName, !link.isEmpty {
                fields.append("objectInitLink=\(link)")
            }
            if let link = record.companionInitializerLinkName, !link.isEmpty {
                fields.append("companionInitLink=\(link)")
            }
            if let link = record.enumStaticInitLinkName, !link.isEmpty {
                fields.append("enumStaticInitLink=\(link)")
            }
        }
        if record.isDataClass { fields.append("dataClass=1") }
        if record.isOpenClass { fields.append("openClass=1") }
        if record.isInnerClass { fields.append("innerClass=1") }
        if record.modality != .final { fields.append("modality=\(record.modality.rawValue)") }
        if record.isSealedClass { fields.append("sealedClass=1") }
        if record.isFunInterface { fields.append("funInterface=1") }
        if record.isValueClass { fields.append("valueClass=1") }
        if record.isExpect { fields.append("expect=1") }
        if record.isActual { fields.append("actual=1") }
        return fields.joined(separator: " ")
    }
}
