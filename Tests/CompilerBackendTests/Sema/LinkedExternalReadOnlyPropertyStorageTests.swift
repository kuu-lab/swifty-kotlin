@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedExternalReadOnlyPropertyStorageTests {
    private let contracts = [
        (owner: "kotlinx.cinterop.CPointer", property: "pointed", link: "kk_cpointer_pointed"),
        (owner: "java.io.File", property: "path", link: "__kk_file_path"),
    ]

    private let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.IntVar
        import java.io.File
        fun pointer(p: CPointer<IntVar>): IntVar = p.pointed
        fun safePointer(p: CPointer<IntVar>?): IntVar? = p?.pointed
        fun pointerReference(): (CPointer<IntVar>) -> IntVar = CPointer<IntVar>::pointed
        fun file(f: File): String = f.path
        fun safeFile(f: File?): String? = f?.path
        fun fileReference(): (File) -> String = File::path
        class Ordinary(val stored: Int) {
            val computed: Int get() = stored
            var withField: Int = 0
                get() = field
                set(value) { field = value }
        }
        """

    private func addFixture(to ctx: CompilationContext, authored: Bool) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let paths = ["__bundled_kotlin/internal/Annotations.kt", "__bundled_java/io/File.kt"]
            + (authored ? ["__bundled_kotlinx/cinterop/CPointer.kt", "__bundled_native/File.kt"] : [])
        for path in paths {
            let source = try #require(sources.first { $0.path == path }, "Missing actual catalog file: \(path)")
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func directSourceAndBareLayout(authored: Bool) throws {
        let path = "/virtual/external-readonly-layout.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        try addFixture(to: ctx, authored: authored)
        try runToKIR(ctx)
        try verify(ctx, authored: authored, imported: false)
    }

    @Test(arguments: [false, true])
    func freshAndLegacyArtifactLayout(authored: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("LinkedReadonly.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "LinkedReadonly", emit: .library, outputPath: artifact.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
        )
        try addFixture(to: producer, authored: authored)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        var legacyOffsets: [String: Int] = [:]
        for contract in contracts {
            let owner = try #require(producer.symbol(contract.owner))
            let property = try #require(producer.symbol(contract.owner + "." + contract.property))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(sema.symbols.isSourceBackedSymbol(property) == authored)
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
            #expect(sema.symbols.symbol(property)?.flags.contains(.sourceStorageFreeExternalGetter) == authored)
            if authored {
                #expect(layout.fieldOffsets[property] == nil, "Linked source getter has no stored field: \(contract.owner)")
            } else {
                // The legacy synthetic representation is not ordered like
                // the former authored nominal. Compare the actual producer
                // slot, not the old authored-source layout offset.
                legacyOffsets[contract.owner] = try #require(layout.fieldOffsets[property])
            }
        }
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadataPath)))
        for contract in contracts {
            let record = try #require(records.first {
                $0.fqName == contract.owner + "." + contract.property && $0.kind == .property
            })
            let owner = try #require(records.first { $0.fqName == contract.owner && $0.kind == .class })
            #expect(record.externalLinkName == contract.link)
            #expect(record.propertyGetterExternalLinkName == contract.link)
            let field = owner.fieldOffsets?.contains(contract.property + "@") == true
            #expect(field == !authored, "Preserve actual legacy layout; omit source getter field: \(contract.owner)")
            if let offset = legacyOffsets[contract.owner] {
                #expect(owner.fieldOffsets?.contains(contract.property + "@" + String(offset)) == true)
            }
        }
        let path = "/virtual/linked-readonly-consumer.kt"
        let consumer = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: artifact.path, allowDefaultStdlibLibrary: false
        )
        _ = consumer.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, authored: authored, imported: true, legacyOffsets: legacyOffsets)
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        try #require(!consumer.diagnostics.hasError)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for contract in contracts {
            #expect(llvm.split(separator: "\n").contains { $0.contains("call") && $0.contains("@\(contract.link)(") })
        }
    }

    private func verify(
        _ ctx: CompilationContext, authored: Bool, imported: Bool, legacyOffsets: [String: Int] = [:]
    ) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        for contract in contracts {
            let owner = try #require(ctx.symbol(contract.owner))
            let property = try #require(ctx.symbol(contract.owner + "." + contract.property))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(sema.symbols.isSourceBackedSymbol(property) == (authored || imported))
            #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
            #expect(sema.symbols.externalLinkName(for: property) == contract.link)
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
            #expect(sema.symbols.symbol(property)?.flags.contains(.sourceStorageFreeExternalGetter) == (authored && !imported))
            if authored {
                #expect(layout.fieldOffsets[property] == nil, "Source-linked getter must have no instance field")
            } else if imported {
                let expected = try #require(legacyOffsets[contract.owner])
                #expect(layout.fieldOffsets[property] == expected,
                        "Legacy imported owner retains the actual producer field offset")
            }
            let calls = functions.flatMap(\.body).filter {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == contract.link && args.count == 1
            }
            #expect(calls.count >= 3, "Direct/safe/callable-reference runtime link missing: \(contract.link)")
        }
        let ordinary = try #require(ctx.symbol("Ordinary"))
        let stored = try #require(ctx.symbol("Ordinary.stored"))
        let computed = try #require(ctx.symbol("Ordinary.computed"))
        let withField = try #require(ctx.symbol("Ordinary.withField"))
        let layout = try #require(sema.symbols.nominalLayout(for: ordinary))
        let backing = try #require(sema.symbols.backingFieldSymbol(for: withField))
        #expect(layout.fieldOffsets[stored] != nil)
        #expect(layout.fieldOffsets[computed] == nil)
        #expect(layout.fieldOffsets[backing] != nil)
    }
}
