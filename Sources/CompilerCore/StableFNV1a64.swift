package enum StableFNV1a64 {
    private static let offsetBasis: UInt64 = 0xCBF2_9CE4_8422_2325
    private static let leanChunkSize = 16 * 1024

    package struct Hasher {
        private var state = StableFNV1a64.offsetBasis
        private var pending: [UInt8] = []

        package init() {}

        package mutating func update<C: Collection>(bytes: C) where C.Element == UInt8 {
            let copied = bytes.withContiguousStorageIfAvailable { buffer -> Bool in
                appendContiguous(buffer)
                return true
            } ?? false
            if copied {
                return
            }
            updateSequence(bytes)
        }

        package mutating func update<S: Sequence>(bytes: S) where S.Element == UInt8 {
            updateSequence(bytes)
        }

        private mutating func updateSequence<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
            var iterator = bytes.makeIterator()
            while let byte = iterator.next() {
                pending.append(byte)
                if pending.count == StableFNV1a64.leanChunkSize {
                    flushPending()
                }
            }
        }

        private mutating func appendContiguous(_ bytes: UnsafeBufferPointer<UInt8>) {
            var remaining = bytes[...]
            while !remaining.isEmpty {
                let amount = min(StableFNV1a64.leanChunkSize - pending.count, remaining.count)
                pending.append(contentsOf: remaining.prefix(amount))
                remaining = remaining.dropFirst(amount)
                if pending.count == StableFNV1a64.leanChunkSize {
                    flushPending()
                }
            }
        }

        package func hexString(zeroPadded: Bool = true) -> String {
            let digest: UInt64
            if pending.isEmpty {
                digest = state
            } else {
                digest = requireLeanResult(LeanParser.fnv1a64(state: state, bytes: pending))
            }
            let digits = String(digest, radix: 16)
            guard zeroPadded, digits.count < 16 else {
                return digits
            }
            return String(repeating: "0", count: 16 - digits.count) + digits
        }

        private mutating func flushPending() {
            state = requireLeanResult(LeanParser.fnv1a64(state: state, bytes: pending))
            pending.removeAll(keepingCapacity: true)
        }
    }

    package static func hex(_ value: String, zeroPadded: Bool = true) -> String {
        var hasher = Hasher()
        hasher.update(bytes: value.utf8)
        return hasher.hexString(zeroPadded: zeroPadded)
    }
}
