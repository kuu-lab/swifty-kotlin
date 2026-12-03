import Foundation

public enum LeanClosureWritesPreservePlanner {
    public struct WriteEvidenceInput {
        public let deferred: Bool
        public let hasValue: Bool
        public let capturesEmpty: Bool
        public let typeOk: Bool
        public let subtypeOk: Bool

        public init(deferred: Bool, hasValue: Bool, capturesEmpty: Bool, typeOk: Bool, subtypeOk: Bool) {
            self.deferred = deferred
            self.hasValue = hasValue
            self.capturesEmpty = capturesEmpty
            self.typeOk = typeOk
            self.subtypeOk = subtypeOk
        }
    }

    public static func preserve(writes: [WriteEvidenceInput]) -> Bool {
        let flags = writes.map { write -> UInt64 in
            var bits: UInt64 = 0
            if write.deferred { bits += 1 }
            if write.hasValue { bits += 2 }
            if write.capturesEmpty { bits += 4 }
            if write.typeOk { bits += 8 }
            if write.subtypeOk { bits += 16 }
            return bits
        }
        if let result = LeanParser.runScan(ClosureWritesPreserveInput(words: [UInt64(writes.count)] + flags)),
           result.valid != 0 {
            return result.preserve != 0
        }
        return fallback(writes: writes)
    }

    public static func writePreserves(_ write: WriteEvidenceInput) -> Bool {
        guard write.deferred else { return true }
        return write.hasValue && write.capturesEmpty && write.typeOk && write.subtypeOk
    }

    public static func fallback(writes: [WriteEvidenceInput]) -> Bool {
        writes.allSatisfy(writePreserves)
    }
}
