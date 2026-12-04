struct FingerprintExprNormalization: Equatable {
    let isInvalid: Bool
    let number: Int
    let isFirst: Bool
}

struct FingerprintLabelNormalization: Equatable {
    let number: Int
    let isFirst: Bool
}

struct FingerprintIDNormalizationPlan: Equatable {
    let exprs: [FingerprintExprNormalization]
    let labels: [FingerprintLabelNormalization]
}

extension LeanParser {
    static func fingerprintIDNormalization(
        exprIDs: [UInt32],
        labelIDs: [UInt32]
    ) -> FingerprintIDNormalizationPlan? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity((exprIDs.count + labelIDs.count) * 4)
        func append(_ value: UInt32) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
            bytes.append(UInt8((value >> 16) & 0xff))
            bytes.append(UInt8((value >> 24) & 0xff))
        }
        exprIDs.forEach(append)
        labelIDs.forEach(append)
        let expectedCount = 2 + exprIDs.count * 3 + labelIDs.count * 2
        guard let result = runScan(
            FingerprintIDNormalizationInput(
                bytes: bytes,
                exprCount: UInt64(exprIDs.count),
                labelCount: UInt64(labelIDs.count)
            ),
            capacityBoost: expectedCount
        ), result.words.count == expectedCount,
              result.words[0] == UInt64(exprIDs.count),
              result.words[1] == UInt64(labelIDs.count)
        else { return nil }

        var exprs: [FingerprintExprNormalization] = []
        var labels: [FingerprintLabelNormalization] = []
        var offset = 2
        for index in exprIDs.indices {
            let invalid = result.words[offset]
            let number = result.words[offset + 1]
            let first = result.words[offset + 2]
            offset += 3
            guard invalid <= 1, first <= 1, number <= UInt64(Int.max) else { return nil }
            let isInvalid = invalid == 1
            if isInvalid != (exprIDs[index] == UInt32(bitPattern: KIRExprID.invalid.rawValue)) { return nil }
            exprs.append(FingerprintExprNormalization(isInvalid: isInvalid, number: Int(number), isFirst: first == 1))
        }
        for _ in labelIDs.indices {
            let number = result.words[offset]
            let first = result.words[offset + 1]
            offset += 2
            guard first <= 1, number <= UInt64(Int.max) else { return nil }
            labels.append(FingerprintLabelNormalization(number: Int(number), isFirst: first == 1))
        }
        return FingerprintIDNormalizationPlan(exprs: exprs, labels: labels)
    }
}
