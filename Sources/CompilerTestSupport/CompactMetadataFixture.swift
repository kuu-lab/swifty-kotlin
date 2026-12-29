@testable import CompilerCore
import Foundation

extension MetadataEncoder {
    /// Build current compact metadata with the real producer's index, but
    /// retain deliberately raw record bodies (including malformed bytes) in
    /// fixtures testing lazy validation. Opaque payloads are supplied by the
    /// caller. Only their offset/length words are replaced.
    package func serializeCompactIndexedFixture(
        _ records: [MetadataRecord], recordBodies: [Data]
    ) -> Data {
        precondition(records.count == recordBodies.count)
        precondition(recordBodies.allSatisfy { !$0.isEmpty })
        var data = serializeCompactIndexed(records)
        guard let index = CompactMetadataIndex.decode(data),
              index.entries.count == records.count,
              records.count <= index.bodyStart / CompactMetadataIndex.entrySize
        else { preconditionFailure("Unable to construct current compact metadata fixture") }
        let tableStart = index.bodyStart - records.count * CompactMetadataIndex.entrySize
        data.removeSubrange(index.bodyStart ..< data.count)
        var body = Data()
        for (index, bytes) in recordBodies.enumerated() {
            let entry = tableStart + index * CompactMetadataIndex.entrySize
            var offsetAndLength = Data()
            CompactMetadataIndex.append(UInt64(body.count), to: &offsetAndLength)
            CompactMetadataIndex.append(UInt64(bytes.count), to: &offsetAndLength)
            data.replaceSubrange(entry ..< entry + offsetAndLength.count, with: offsetAndLength)
            body.append(bytes)
        }
        data.append(body)
        return data
    }
}
