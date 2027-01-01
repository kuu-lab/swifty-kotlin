@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RuntimeExternalVTableMetadataTests {
    @Test
    func bareInputStreamRecordsReferenceBothOrdinarySameArityRuntimeOverloads() throws {
        let ctx = try semaContext(from: """
            import java.io.InputStream
            open class GeneratedParent : InputStream() {
                override fun read(): Int = 65
                override fun read(buffer: ByteArray, offset: Int, count: Int): Int =
                    super.read(buffer, offset, count)
                override fun available(): Int = super.available()
                override fun close() { super.close() }
            }
            class GeneratedChild : GeneratedParent() {
                override fun read(): Int = 66
            }
            """)
        let sema = try #require(ctx.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false
        )
        let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
        #expect(!decoded.contains { $0.fqName.hasPrefix("java.io.InputStream.") })
        let child = try #require(decoded.first { $0.fqName == "GeneratedChild" })
        let token = try #require(child.vtableSlots)
        let owner = ["GeneratedChild"].map(ctx.interner.intern)
        let diagnostics = DiagnosticEngine()
        let rows = try #require(DataFlowSemaPhase().parseImportedVTableSlots(
            token: token, diagnostics: diagnostics, metadataPath: "fixture", ownerFQName: owner,
            interner: ctx.interner
        ))
        #expect(!diagnostics.hasError)
        let overloads = rows.filter { $0.runtimeProviderLink == "__kk_input_stream_read_bytes" }
        #expect(overloads.count == 2)
        #expect(Set(overloads.map(\.slot)) == [4, 5])
        #expect(Set(overloads.compactMap(\.typeSignature)).count == 2)
        #expect(rows.contains { $0.runtimeProviderLink == "__kk_input_stream_read_range" && $0.slot == 6 })
        #expect(rows.contains { $0.runtimeProviderLink == "__kk_input_stream_available_throwing" && $0.slot == 2 })
        #expect(rows.contains { $0.runtimeProviderLink == nil && $0.fqName == ["GeneratedChild", "read"].map(ctx.interner.intern) && $0.slot == 1 })
        #expect(rows.contains { $0.runtimeProviderLink == nil && $0.fqName == ["GeneratedParent", "read"].map(ctx.interner.intern) && $0.slot == 6 })
    }

    @Test
    func authoredReaderProviderReferencesAreNotSyntheticOrReexported() throws {
        let ctx = try semaContext(from: """
            import java.io.Reader
            class CustomReader : Reader() {
                override fun read(buffer: CharArray, offset: Int, length: Int): Int = -1
                override fun close() {}
            }
            """, bundledStdlibFiles: ["native/Reader.kt"])
        let sema = try #require(ctx.sema)
        let fileIDs = Set(ctx.sourceManager.fileIDs().filter {
            ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
        }.map(\.rawValue))
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
            excludeSourceFileIDs: fileIDs
        )
        #expect(!records.contains { $0.fqName == "java.io.Reader.read" })
        let child = try #require(records.first { $0.fqName == "CustomReader" })
        let token = try #require(child.vtableSlots)
        #expect(token.contains("rfunc:__kk_reader_read_range:java.io.Reader.read#3#0#"))
        #expect(token.contains("rfunc:__kk_reader_read:java.io.Reader.read#1#0#"))
        let user = try #require(sema.symbols.lookup(fqName: ["CustomReader", "read"].map(ctx.interner.intern)))
        // A well-known external link spelling alone is never provider authority.
        sema.symbols.setExternalLinkName("__kk_reader_read_range", for: user)
        #expect(MetadataEncoder.referencedRuntimeClassMethodLink(
            try #require(sema.symbols.symbol(user)), symbols: sema.symbols, types: sema.types,
            bundledSourceFileIDs: fileIDs
        ) == nil)
    }

    @Test
    func internalProviderSlotsRequirePublishedABI() throws {
        let ctx = try semaContext(from: """
            import java.io.Reader
            fun read(reader: Reader, bytes: CharArray) = reader.read(bytes)
            """, bundledStdlibFiles: ["native/Reader.kt"])
        let sema = try #require(ctx.sema)
        let reader = ["java", "io", "Reader", "read"].map(ctx.interner.intern)
        let method = try #require(sema.symbols.lookupAll(fqName: reader).first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        })
        let files = Set(ctx.sourceManager.fileIDs().filter {
            ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
        }.map(\.rawValue))
        sema.symbols.setVisibility(.internal, for: method)
        let symbol = try #require(sema.symbols.symbol(method))
        for annotation in ["", "other.PublishedApi", "kotlin.PublishedApi"] {
            let metadata = annotation.isEmpty ? [] : [MetadataAnnotationRecord(annotationFQName: annotation)]
            sema.symbols.setAnnotations(metadata, for: method)
            let link = MetadataEncoder.referencedRuntimeClassMethodLink(
                symbol, symbols: sema.symbols, types: sema.types, bundledSourceFileIDs: files
            )
            #expect(link == (annotation == "kotlin.PublishedApi" ? "__kk_reader_read" : nil))
        }
    }

    @Test
    func legacyJobSupportCancelCompatibilityRequiresExactSlotAndPhysicalLinks() {
        let interner = StringInterner()
        let exact = ["kotlinx", "coroutines", "JobSupport", "cancel"]
        let checked = "__kk_job_cancel_with_cause_checked"
        let legacy = "kk_job_cancel_with_cause"
        let rows: [([String], Int, Int, String, String, Bool)] = [
            (exact, 1, 7, legacy, checked, true),
            (exact, 0, 7, legacy, checked, false),
            (exact, 1, 8, legacy, checked, false),
            (["other", "JobSupport", "cancel"], 1, 7, legacy, checked, false),
            (exact, 1, 7, "kk_job_cancel", checked, false),
            (exact, 1, 7, legacy, "__kk_job_complete_checked", false),
            (exact, 1, 7, checked, checked, false),
        ]
        for (fqName, arity, slot, oldLink, newLink, expected) in rows {
            let reference = RuntimeExternalVTableReference(
                fqName: fqName.map(interner.intern), arity: arity,
                typeSignature: "F1<RLkotlinx.coroutines.JobSupport;,Q<A>,U>",
                externalLinkName: oldLink, slot: slot, metadataPath: "provider.kklib"
            )
            #expect(DataFlowSemaPhase.isLegacyJobSupportCancelSlot(reference, providerLink: newLink, interner: interner) == expected)
        }
    }

    @Test(arguments: [false, true])
    func pendingReferencesResolveAgainstActualCurrentProviderLayout(bundled: Bool) throws {
        let ctx = try semaContext(from: """
            import java.io.Reader
            class CustomReader : Reader() {
                override fun read(buffer: CharArray, offset: Int, length: Int): Int = -1
                override fun close() {}
            }
            """, bundledStdlibFiles: bundled ? ["native/Reader.kt"] : [])
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookup(fqName: ["java", "io", "Reader"].map(ctx.interner.intern)))
        let method = try #require(sema.symbols.lookupAll(fqName: ["java", "io", "Reader", "read"].map(ctx.interner.intern)).first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        })
        let child = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("CustomReader")]))
        let full = try #require(sema.symbols.nominalLayout(for: child))
        let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[method])
        let methodSymbol = try #require(sema.symbols.symbol(method))
        let signature = NameMangler().mangledSignature(
            for: methodSymbol, symbols: sema.symbols, types: sema.types, nameResolver: { ctx.interner.resolve($0) }
        )
        let files = Set(ctx.sourceManager.fileIDs().filter {
            ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
        }.map(\.rawValue))
        var partialSlots = full.vtableSlots
        partialSlots.removeValue(forKey: method)
        for (recordedSlot, recordedSignature, recordedLink, valid) in [
            (slot, signature, "__kk_reader_read", true),
            (slot + 1, signature, "__kk_reader_read", false),
            (slot, signature + "wrong", "__kk_reader_read", false),
            (slot, signature, "__kk_input_stream_read_bytes", false),
        ] {
            let reference = RuntimeExternalVTableReference(
                fqName: methodSymbol.fqName, arity: 1, typeSignature: recordedSignature,
                externalLinkName: recordedLink, slot: recordedSlot, metadataPath: "fixture"
            )
            let pending = NominalLayout(
                objectHeaderWords: full.objectHeaderWords, instanceFieldCount: full.instanceFieldCount,
                instanceSizeWords: full.instanceSizeWords, fieldOffsets: full.fieldOffsets,
                vtableSlots: partialSlots, itableSlots: full.itableSlots,
                vtableSize: full.vtableSize, itableSize: full.itableSize, superClass: full.superClass,
                pendingRuntimeExternalSlots: [reference]
            )
            let roundTrip = try JSONDecoder().decode(NominalLayout.self, from: JSONEncoder().encode(pending))
            #expect(roundTrip == pending)
            let diagnostics = DiagnosticEngine()
            let resolved = DataFlowSemaPhase().resolveRuntimeProviderLayout(
                roundTrip, inheritedBy: child, symbols: sema.symbols, types: sema.types,
                interner: ctx.interner, diagnostics: diagnostics, bundledSourceFileIDs: files
            )
            #expect(resolved.pendingRuntimeExternalSlots == nil)
            #expect(diagnostics.hasError != valid)
            #expect(resolved.vtableSlots == (valid ? full.vtableSlots : partialSlots))
        }
        let oldEncoded = try JSONEncoder().encode(full)
        let json = try #require(JSONSerialization.jsonObject(with: oldEncoded) as? [String: Any])
        #expect(json["pendingRuntimeExternalSlots"] == nil)
        #expect(try JSONDecoder().decode(NominalLayout.self, from: oldEncoded) == full)
    }

    @Test(arguments: [
        "rfunc:unknown_abi:java.io.InputStream.read#1#0#F1<RLjava.io.InputStream;,Lkotlin.ByteArray;,I>@5",
        "rfunc:__kk_input_stream_read_bytes:java.io.InputStream.read#1#0@5",
        "rfunc:__kk_input_stream_read_bytes:java.io.InputStream.read#-1#0#F1<RLjava.io.InputStream;,Lkotlin.ByteArray;,I>@5",
        "rfunc:__kk_input_stream_read_bytes:java.io.InputStream.read#1#1#F1<RLjava.io.InputStream;,Lkotlin.ByteArray;,I>@5",
    ])
    func malformedExternalReferenceNeverBecomesLegacyRow(row: String) throws {
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let parsed = try #require(DataFlowSemaPhase().parseImportedVTableSlots(
            token: "v2:" + row + "|Legacy.read#0#0@1",
            diagnostics: diagnostics, metadataPath: "fixture", ownerFQName: [interner.intern("Child")],
            interner: interner
        ))
        #expect(diagnostics.hasError)
        #expect(parsed.count == 1)
        #expect(parsed.first?.runtimeProviderLink == nil)
        #expect(parsed.first?.fqName == ["Legacy", "read"].map(interner.intern))
    }
}
