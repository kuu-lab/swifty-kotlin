@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ImportedEnumCompanionInitializationTests {
    @Test
    func consumerInitializesImportedEnumEntriesBeforeCompanion() throws {
        try compileAndRun(optimization: 0, legacyFormat: false)
    }

    @Test
    func legacyMetadataFormatInitializesImportedEnumEntriesBeforeCompanion() throws {
        try compileAndRun(optimization: 0, legacyFormat: true)
    }

    private func compileAndRun(optimization: Int, legacyFormat: Bool) throws {
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var completed = false
        defer {
            if completed {
                try? FileManager.default.removeItem(at: directory)
            } else {
                print("KUU-5078 failed artifacts retained at \(directory.path)")
            }
        }

        let producer = directory.appendingPathComponent("Library.kt")
        try """
        package dependency

        private var order = 0
        private fun record(tag: Int): Int {
            order = order * 10 + tag
            return tag
        }

        fun observedOrder(): Int = order

        enum class Imported(val value: Int) {
            Alpha(record(1));
            companion object {
                val marker = record(2)
                fun values(index: Int): Int = index + marker
            }
        }
        """.write(to: producer, atomically: true, encoding: .utf8)

        let producerOutput = directory.appendingPathComponent("EnumTriggerLibrary")
        let producerOptions = CompilerOptions(
            moduleName: "EnumTriggerLibrary",
            inputs: [producer.path],
            outputPath: producerOutput.path,
            emit: .library,
            target: TargetTriple.hostDefault(),
            optLevel: level,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: producerOptions))

        let library = producerOutput.appendingPathExtension("kklib")
        let metadataURL = library.appendingPathComponent("metadata.bin")
        let metadata = try Data(contentsOf: metadataURL)
        let records = MetadataDecoder().decode(metadata)
        try #require(records.contains { record in
            record.fqName == "dependency.Imported.$enumEnsureInit$"
                && record.externalLinkName?.isEmpty == false
        })
        try #require(records.contains { record in
            record.fqName == "dependency.Imported.Companion"
                && record.kind == .object
                && record.objectLazyInitializerLinkName?.isEmpty == false
        })
        if legacyFormat {
            try MetadataEncoder().serialize(records).write(
                to: metadataURL,
                atomically: true,
                encoding: .utf8
            )
            let manifestURL = library.appendingPathComponent("manifest.json")
            var manifest = try #require(
                JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any]
            )
            manifest["formatVersion"] = 1
            try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: manifestURL)
            let decodedLegacyRecords = MetadataDecoder().decode(try Data(contentsOf: metadataURL))
            #expect(decodedLegacyRecords.contains { record in
                record.fqName == "dependency.Imported.$enumEnsureInit$"
                    && record.externalLinkName?.isEmpty == false
            })
            #expect(decodedLegacyRecords.contains { record in
                record.fqName == "dependency.Imported.Companion"
                    && record.objectLazyInitializerLinkName?.isEmpty == false
            })
        }

        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        import dependency.Imported
        import dependency.observedOrder

        var validated = 0

        fun main() {
            val marker = Imported.marker
            val entry = Imported.Alpha.value
            val order = observedOrder()
            val generatedCount = Imported.values().size
            val generatedOrdinal = Imported.Alpha.ordinal
            val custom = Imported.values(7)
            val explicit = Imported.Companion.values(7)
            val divisor = if (marker == 2 && entry == 1 && order == 12 && generatedCount == 1 && generatedOrdinal == 0 && custom == 9 && explicit == 9) 1 else 0
            validated = 1 / divisor
        }
        """.write(to: consumer, atomically: true, encoding: .utf8)

        let executable = directory.appendingPathComponent("consumer")
        let consumerOptions = CompilerOptions(
            moduleName: "EnumTriggerConsumer",
            inputs: [consumer.path],
            outputPath: executable.path,
            emit: .executable,
            searchPaths: [library.path],
            target: TargetTriple.hostDefault(),
            optLevel: level,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: consumerOptions))

        let result = try CommandRunner.run(executable: executable.path, arguments: [], timeout: 15)
        try #require(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        try #require(result.stderr.isEmpty)
        completed = true
    }
}
