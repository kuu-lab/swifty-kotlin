@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropOpenVariableLayoutCompatibilityProbeTests {
    private let ownerNames = [
        "kotlinx.cinterop.CVariable", "kotlinx.cinterop.CPrimitiveVar",
        "kotlinx.cinterop.CStructVar", "kotlinx.cinterop.CEnumVar",
        "probe.DirectChild", "probe.StructChild", "probe.EnumChild",
    ]
    private let childSource = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        package probe
        import kotlinx.cinterop.CVariable
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CEnumVar
        class DirectChild : CVariable() { val marker: Int = 7 }
        class StructChild : CStructVar() { val marker: Int = 9 }
        class EnumChild : CEnumVar() { val marker: Int = 11 }
        """
    private let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import probe.DirectChild
        import probe.StructChild
        import probe.EnumChild
        import kotlinx.cinterop.NativePtr
        fun d(c: DirectChild): Int = c.marker
        fun s(c: StructChild): Int = c.marker
        fun e(c: EnumChild): Int = c.marker
        fun raw(c: DirectChild): NativePtr = c.rawPtr
        """

    private func addFixture(to ctx: CompilationContext, authored: Bool) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt"] + (authored ? ["/cinterop/CVariable.kt"] : []) {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    private struct LayoutReceipt: Equatable {
        let extent: Int
        let fields: [String: Int]
    }

    private func receipt(_ ctx: CompilationContext, owner: String) throws -> LayoutReceipt {
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol(owner))
        let layout = try #require(sema.symbols.nominalLayout(for: symbol))
        let fields = Dictionary(uniqueKeysWithValues: layout.fieldOffsets.compactMap { id, offset in
            sema.symbols.symbol(id).map { ($0.fqName.map(ctx.interner.resolve).joined(separator: "."), offset) }
        })
        return LayoutReceipt(extent: layout.instanceSizeWords, fields: fields)
    }

    @Test
    func compareActualAuthoredAndBareOpenOwnerProducerLayouts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = "/virtual/open-variable-child.kt"
        var baseline: [String: LayoutReceipt] = [:]
        for authored in [false, true] {
            let artifact = directory.appendingPathComponent(authored ? "Authored.kklib" : "Legacy.kklib")
            let producer = makeCompilationContext(
                inputs: [path], moduleName: authored ? "Authored" : "Legacy",
                emit: .library, outputPath: artifact.path, includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: path, contents: Data(childSource.utf8))
            try addFixture(to: producer, authored: authored)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let producerReceipts = try Dictionary(uniqueKeysWithValues: ownerNames.map { ($0, try receipt(producer, owner: $0)) })
            if authored {
                #expect(producerReceipts == baseline, "Authored raw getter must preserve the complete legacy inherited field layout")
            } else {
                baseline = producerReceipts
            }
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            let metadataPath = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadataPath)))
            for name in ownerNames.filter({ $0.hasPrefix("probe.") }) {
                let record = try #require(records.first { $0.fqName == name && $0.kind == .class })
                let expected = try #require(producerReceipts[name])
                #expect(record.declaredInstanceSizeWords == expected.extent)
                let markerOffset = try #require(expected.fields[name + ".marker"])
                #expect(record.fieldOffsets?.contains(name + ".marker@" + String(markerOffset)) == true)
                // Current project producers export the own storage row,
                // not an inherited field receipt. Preserve this exact old
                // format rather than inventing compatibility evidence.
                #expect(record.fieldOffsets == name + ".marker@" + String(markerOffset))
            }
        }
        for authored in [false, true] {
            let consumerPath = "/virtual/open-variable-consumer.kt"
            let consumer = makeCompilationContext(
                inputs: [consumerPath], searchPaths: [directory.appendingPathComponent("Legacy.kklib").path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = consumer.sourceManager.addFile(path: consumerPath, contents: Data(usage.utf8))
            try addFixture(to: consumer, authored: authored)
            try runToKIR(consumer)
            try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
            let module = try #require(consumer.kir)
            let raw = try #require(findAllKIRFunctions(in: module).first { consumer.interner.resolve($0.name) == "raw" })
            #expect(raw.body.contains { instruction in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return consumer.interner.resolve(callee) == "kk_cvar_raw_ptr" && arguments.count == 1
            })
            for name in ownerNames.filter({ $0.hasPrefix("probe.") }) {
                let imported = try receipt(consumer, owner: name)
                let expected = try #require(baseline[name])
                #expect(imported.extent == expected.extent)
                #expect(imported.fields[name + ".marker"] == expected.fields[name + ".marker"])
            }
        }
    }
}
