import Foundation

package struct LeanMavenManagedVersionEntry: Equatable {
    package let group: String
    package let artifact: String
    package let version: String

    package init(group: String, artifact: String, version: String) {
        self.group = group
        self.artifact = artifact
        self.version = version
    }
}

package func mergeMavenManagedVersionsWithLean(
    inherited: [LeanMavenManagedVersionEntry],
    explicit: [LeanMavenManagedVersionEntry],
    boms: [[LeanMavenManagedVersionEntry]]
) -> [LeanMavenManagedVersionEntry]? {
    LeanParser.mavenManagedVersions(inherited: inherited, explicit: explicit, boms: boms)
}

extension LeanParser {
    static func mavenManagedVersions(
        inherited: [LeanMavenManagedVersionEntry],
        explicit: [LeanMavenManagedVersionEntry],
        boms: [[LeanMavenManagedVersionEntry]]
    ) -> [LeanMavenManagedVersionEntry]? {
        var input: [UInt64] = []
        func appendString(_ string: String) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }
        func appendEntry(_ entry: LeanMavenManagedVersionEntry) {
            appendString(entry.group)
            appendString(entry.artifact)
            appendString(entry.version)
        }
        func appendEntries(_ entries: [LeanMavenManagedVersionEntry]) {
            input.append(UInt64(entries.count))
            for entry in entries { appendEntry(entry) }
        }

        appendEntries(inherited)
        appendEntries(explicit)
        input.append(UInt64(boms.count))
        for bom in boms { appendEntries(bom) }

        guard let scanResult = runScan(
            MavenManagedVersionsInput(words: input),
            capacityBoost: input.count + 4
        ), scanResult.valid != 0, scanResult.output.count >= 1 else { return nil }
        let outputWords = scanResult.output
        let writtenCount = outputWords.count
        var offset = 0

        func readCount() -> Int? {
            guard offset < writtenCount, outputWords[offset] <= UInt64(Int.max) else { return nil }
            let count = Int(outputWords[offset])
            offset += 1
            return count
        }
        func readString() -> String? {
            guard let length = readCount(), length <= writtenCount - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(length)
            for word in outputWords[offset ..< offset + length] {
                guard word <= 255 else { return nil }
                bytes.append(UInt8(word))
            }
            offset += length
            return String(decoding: bytes, as: UTF8.self)
        }
        func readEntry() -> LeanMavenManagedVersionEntry? {
            guard let group = readString(), let artifact = readString(), let version = readString() else { return nil }
            return LeanMavenManagedVersionEntry(group: group, artifact: artifact, version: version)
        }

        guard let count = readCount(), count <= writtenCount - offset else { return nil }
        var entries: [LeanMavenManagedVersionEntry] = []
        entries.reserveCapacity(count)
        for _ in 0 ..< count {
            guard let entry = readEntry() else { return nil }
            entries.append(entry)
        }
        guard offset == writtenCount else { return nil }
        return entries
    }
}
