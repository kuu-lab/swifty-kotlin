#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Sema.LayoutKeySlotsLeanMigration")
struct LayoutKeySlotsLeanMigrationTests {
    private typealias ReferencePair = (key: String, slot: Int)
    private typealias ReferenceWarning = (entry: String, reason: LeanParser.LayoutKeySlotWarningReason)

    private func referenceParse(_ token: String, separator: Character = ",") -> (pairs: [ReferencePair], warnings: [ReferenceWarning]) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], []) }
        var pairs: [ReferencePair] = []
        var warnings: [ReferenceWarning] = []
        for rawEntry in trimmed.split(separator: separator, omittingEmptySubsequences: true) {
            let entry = String(rawEntry)
            guard let separatorIndex = entry.lastIndex(of: "@") else {
                warnings.append((entry, .missingAt))
                continue
            }
            guard separatorIndex < entry.index(before: entry.endIndex) else {
                warnings.append((entry, .trailingAt))
                continue
            }
            guard let slot = Int(entry[entry.index(after: separatorIndex)...]) else {
                warnings.append((entry, .integerConversion))
                continue
            }
            let key = String(entry[..<separatorIndex])
            guard !key.isEmpty else {
                warnings.append((entry, .emptyKey))
                continue
            }
            pairs.append((key, slot))
        }
        return (pairs, warnings)
    }

    private func leanParse(_ token: String, separator: UInt8 = 0x2C) throws -> (pairs: [ReferencePair], warnings: [ReferenceWarning]) {
        let bytes = Array(token.utf8)
        let plan = try #require(LeanParser.parseLayoutKeySlots(bytes, separator: separator))
        func slice(_ start: Int, _ end: Int) -> String {
            String(decoding: bytes[start ..< end], as: UTF8.self)
        }
        return (
            plan.pairs.map { (slice($0.keyStart, $0.keyEnd), $0.slot) },
            plan.warnings.map { (slice($0.entryStart, $0.entryEnd), $0.reason) }
        )
    }

    @Test
    func keySlotParsingMatchesLegacyOrderAndRecovery() throws {
        let inputs = [
            "", "a@1", "a@1,b@2", "a@x@3", "a@-2", "a@+2", "a@-0",
            "a@9223372036854775807", "a@-9223372036854775808",
            "a@9223372036854775808", "a@-9223372036854775809",
            "@1", "@x", "a@", "a", "bad,a@2", ",a@2,,", " a@2\t",
            "\u{2028}a@3\u{3000}", "\u{200b}a@4\u{200b}", "bad,a@-2,b@x,c@3", "a@ 1", "a@1 ",
        ]
        for token in inputs {
            let expected = referenceParse(token)
            let actual = try leanParse(token)
            #expect(actual.pairs.map { [$0.key, String($0.slot)] } == expected.pairs.map { [$0.key, String($0.slot)] })
            #expect(actual.warnings.map { [$0.entry, String($0.reason.rawValue)] } == expected.warnings.map { [$0.entry, String($0.reason.rawValue)] })
        }
        let piped = try leanParse("a@1|b@2", separator: 0x7C)
        #expect(piped.pairs.map(\.key) == ["a", "b"])
        #expect(piped.pairs.map(\.slot) == [1, 2])
    }

    @Test
    func v2VTableImportsUsePipeSeparatorWithoutSplittingTypeSignatures() {
        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let owner = ["owner", "Type"].map(interner.intern)

        let entries = phase.parseImportedVTableSlots(
            token: "v2:example.Type.method#0#0#kotlin.Function1<kotlin.Int,kotlin.Unit>@1|broken|@3|pset:example.Type.value@2",
            diagnostics: diagnostics,
            metadataPath: "metadata.bin",
            ownerFQName: owner,
            interner: interner
        )

        #expect(entries.count == 2)
        #expect(entries[0].fqName.map(interner.resolve) == ["example", "Type", "method"])
        #expect(entries[0].slot == 1)
        #expect(entries[0].typeSignature == "kotlin.Function1<kotlin.Int,kotlin.Unit>")
        #expect(entries[0].propertyAccessorKind == nil)
        #expect(entries[1].fqName.map(interner.resolve) == ["example", "Type", "value"])
        #expect(entries[1].slot == 2)
        #expect(entries[1].propertyAccessorKind == .setter)
        #expect(diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }.count == 2)
    }

    @Test
    func fieldAndInterfaceImportsUsePairsAndReportWarningKinds() throws {
        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let owner = ["owner", "Type"].map(interner.intern)

        let fields = phase.parseImportedFieldOffsets(
            token: "broken,com.example.value@-2,@4,com.example.ok@5",
            diagnostics: diagnostics,
            metadataPath: "metadata.bin",
            ownerFQName: owner,
            interner: interner
        )
        #expect(fields.map { $0.fqName.map(interner.resolve).joined(separator: ".") } == [
            "com.example.value", "com.example.ok",
        ])
        #expect(fields.map(\.offset) == [-2, 5])

        let interfaces = phase.parseImportedITableSlots(
            token: "com.example.I@7,alsoBroken,com.example.J@9223372036854775807",
            diagnostics: diagnostics,
            metadataPath: "metadata.bin",
            ownerFQName: owner,
            interner: interner
        )
        #expect(interfaces.map { $0.fqName.map(interner.resolve).joined(separator: ".") } == [
            "com.example.I", "com.example.J",
        ])
        #expect(interfaces.map(\.slot) == [7, Int.max])

        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
        #expect(warnings.count == 3)
        #expect(warnings[0].message.contains("broken (owner.Type)"))
        #expect(warnings[1].message.contains("@4"))
        #expect(!warnings[1].message.contains("(owner.Type)"))
        #expect(warnings[2].message.contains("alsoBroken (owner.Type)"))
    }
}
#endif
