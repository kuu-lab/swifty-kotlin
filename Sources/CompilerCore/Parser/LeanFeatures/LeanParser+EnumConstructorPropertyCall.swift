import Foundation

enum EnumConstructorPropertyAccess: UInt8 {
    case getter = 1
    case setter = 2

    var prefix: String {
        switch self {
        case .getter: EnumPropertyHelperNames.getterPrefix
        case .setter: EnumPropertyHelperNames.setterPrefix
        }
    }
}

struct EnumConstructorPropertyPlaceholder: Equatable {
    let access: EnumConstructorPropertyAccess
    let classIDBits: UInt32
    let propertyName: String
    let helperName: String
}

enum EnumConstructorPropertyParseOutcome: Equatable {
    case noMatch
    case match(EnumConstructorPropertyPlaceholder)
}

struct EnumConstructorPropertyRewritePlan: Equatable {
    let rewrite: Bool
    let useExistingResult: Bool
    let resultTypeBits: UInt32
}

extension LeanParser {
    /// Parses the ID-bearing placeholder callee through the generated typed
    /// Lean scan binding. `nil` means the typed transport itself failed;
    /// `.noMatch` is the proven parser's decision to keep the instruction.
    static func enumConstructorPropertyParse(
        callee: String,
        argumentCount: Int,
        symbolIsNil: Bool
    ) -> EnumConstructorPropertyParseOutcome? {
        guard argumentCount >= 0 else { return nil }
        let calleeBytes = Array(callee.utf8)
        guard let result = runScan(
            EnumConstructorPropertyParseInput(
                bytes: calleeBytes,
                argumentCount: UInt64(argumentCount),
                symbolIsNil: symbolIsNil
            ),
            // The packed result carries both the property and the stable
            // helper, so it can asymptotically be twice the callee size.
            capacityBoost: (calleeBytes.count + 7) / 8
        ) else { return nil }

        guard result.valid else {
            guard result.access == 0, result.classIDBits == 0,
                  result.propertyByteCount == 0, result.helperByteCount == 0,
                  result.packedBytes.isEmpty
            else { return nil }
            return .noMatch
        }
        guard let access = EnumConstructorPropertyAccess(rawValue: result.access),
              result.propertyByteCount <= UInt64(Int.max),
              result.helperByteCount <= UInt64(Int.max)
        else { return nil }

        let propertyCount = Int(result.propertyByteCount)
        let helperCount = Int(result.helperByteCount)
        let (byteCount, byteCountOverflowed) = propertyCount.addingReportingOverflow(helperCount)
        guard propertyCount > 0, !byteCountOverflowed,
              result.packedBytes.count == (byteCount + 7) / 8
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.packedBytes[index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        let propertyBytes = Array(bytes.prefix(propertyCount))
        let helperBytes = Array(bytes.dropFirst(propertyCount))
        guard helperBytes.count == helperCount else { return nil }

        // Transport validation only: the stable helper is constructed in Lean
        // as accessor prefix + property, with no owner symbol ID component.
        let expectedPrefix = Array(access.prefix.utf8)
        guard helperBytes.starts(with: expectedPrefix),
              Array(helperBytes.dropFirst(expectedPrefix.count)) == propertyBytes
        else { return nil }

        return .match(EnumConstructorPropertyPlaceholder(
            access: access,
            classIDBits: result.classIDBits,
            propertyName: String(decoding: propertyBytes, as: UTF8.self),
            helperName: String(decoding: helperBytes, as: UTF8.self)
        ))
    }

    /// Runs the rewrite/result-slot decision through the generated typed word
    /// binding. Type IDs are transported as their UInt32 bit patterns.
    static func enumConstructorPropertyRewritePlan(
        access: EnumConstructorPropertyAccess,
        classIsEnum: Bool,
        helperFound: Bool,
        resultExists: Bool,
        propertyTypeAvailable: Bool,
        propertyType: TypeID,
        anyType: TypeID,
        unitType: TypeID
    ) -> EnumConstructorPropertyRewritePlan? {
        guard let result = runWordBatch([EnumConstructorPropertyPlanInput(
            access: access.rawValue,
            classIsEnum: classIsEnum,
            helperFound: helperFound,
            resultExists: resultExists,
            propertyTypeAvailable: propertyTypeAvailable,
            propertyType: UInt32(bitPattern: propertyType.rawValue),
            anyType: UInt32(bitPattern: anyType.rawValue),
            unitType: UInt32(bitPattern: unitType.rawValue)
        )])?.first else { return nil }

        guard !result.useExistingResult || result.resultType == 0,
              result.rewrite || (!result.useExistingResult && result.resultType == 0)
        else { return nil }
        return EnumConstructorPropertyRewritePlan(
            rewrite: result.rewrite,
            useExistingResult: result.useExistingResult,
            resultTypeBits: result.resultType
        )
    }
}
