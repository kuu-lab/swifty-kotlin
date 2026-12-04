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
    private static let mavenManagedVersionsEntry = featureSymbol(
        "kswiftk_lean_parser_maven_managed_versions", as: WordPlan.self
    )

    /// Transports module and version strings as length-prefixed UTF-8 byte words.
    /// Parent/explicit/BOM precedence is decided in Lean.
    static func mavenManagedVersions(
        inherited: [LeanMavenManagedVersionEntry],
        explicit: [LeanMavenManagedVersionEntry],
        boms: [[LeanMavenManagedVersionEntry]]
    ) -> [LeanMavenManagedVersionEntry]? {
        guard let plan = mavenManagedVersionsEntry else { return nil }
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

        var outputWords = [UInt64](repeating: 0, count: input.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            outputWords.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress
                else { return UInt64.max }
                return plan(inputBase, input.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 1, written <= UInt64(outputWords.count) else { return nil }
        let writtenCount = Int(written)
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
