@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct SignedCInteropValueArtifactTests {
    @Test
    func partialStdlibArtifactPreservesSignedValueAccessorOwnership() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("SignedValues.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "SignedValues", emit: .library, outputPath: library.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
        )
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/SignedPrimitiveVars.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = producer.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))

        let path = "/virtual/signed-value-artifact-consumer.kt"
        let consumer = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer").path,
            includeStdlib: false,
            stdlibLibraryPath: library.path, allowDefaultStdlibLibrary: false
        )
        _ = consumer.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.ShortVar
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.NativePtr
            fun copyShort(p: ShortVar, v: Short): Short {
                p.value = v
                val ptr: CPointer<ShortVar> = p.ptr
                return p.value
            }
            fun copyInt(p: IntVar, v: Int): Int {
                p.value = v
                val raw: NativePtr = p.rawPtr
                return p.value
            }
            fun copyLong(p: LongVar, v: Long): Long {
                p.value = v
                return p.value
            }
            """.utf8))
        try runToKIR(consumer)
        try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
        let sema = try #require(consumer.sema)
        let module = try #require(consumer.kir)
        var importedAccessorLinks: [String] = []
        for (owner, consumerName, expectedType) in [
            ("ShortVar", "copyShort", sema.types.shortType),
            ("IntVar", "copyInt", sema.types.intType),
            ("LongVar", "copyLong", sema.types.longType),
        ] {
            let propertyFQName = ["kotlinx", "cinterop", owner, "value"].map(consumer.interner.intern)
            let properties = sema.symbols.lookupAll(fqName: propertyFQName).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.isImportedStdlibSymbol(property))
            #expect(sema.symbols.propertyType(for: property) == expectedType)
            #expect(sema.symbols.externalLinkName(for: property)?.isEmpty != false)
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
            let user = try #require(findAllKIRFunctions(in: module).first {
                consumer.interner.resolve($0.name) == consumerName
            })
            for (accessor, expectedArguments) in [(getter, 1), (setter, 2)] {
                let linkage = try #require(sema.symbols.externalLinkName(for: accessor))
                #expect(!linkage.isEmpty)
                importedAccessorLinks.append(linkage)
                // Ordinary accessor KIR names are get/set; the attached
                // semantic symbol carries its exact producer linkage.
                #expect(user.body.contains { instruction in
                    guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
                    return symbol == accessor && arguments.count == expectedArguments
                })
            }
        }
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        let ir = try String(contentsOfFile: #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for link in importedAccessorLinks {
            #expect(ir.split(separator: "\n").contains { line in
                line.contains("call ") && (line.contains("@\(link)(") || line.contains("@\"\(link)\"("))
            }, "Missing producer accessor call \(link)")
        }
    }
}
