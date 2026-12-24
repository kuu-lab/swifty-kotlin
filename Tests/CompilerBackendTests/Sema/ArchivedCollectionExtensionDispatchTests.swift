@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ArchivedCollectionExtensionDispatchTests {
    @Test
    func importedOverrideUsesItsProducerLinkage() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("OverrideLibrary.kklib")

        try withTemporaryFile(contents: """
        package producer
        fun Collection<Int?>.requireNoNulls(): String = "imported"
        """) { path in
            let producer = makeCompilationContext(
                inputs: [path], moduleName: "OverrideLibrary", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToLowering(producer)
            try CodegenPhase().run(producer)
        }
        try withTemporaryFile(contents: """
        package consumer
        import producer.requireNoNulls
        private fun Collection<Int?>.requireNoNulls(): String = "package"
        fun use(values: Collection<Int?>): String = values.requireNoNulls()
        """) { path in
            let consumer = makeCompilationContext(
                inputs: [path], searchPaths: [library.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(consumer)
            let sema = try #require(consumer.sema)
            let interner = consumer.interner
            let fqn = ["producer", "requireNoNulls"].map(interner.intern)
            let imported = try #require(sema.symbols.lookupAll(fqName: fqn).first {
                sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == true
            })
            let linkage = try #require(sema.symbols.externalLinkName(for: imported))
            let module = try #require(consumer.kir)
            let function = try #require(findAllKIRFunctions(in: module).first {
                $0.name == interner.intern("use")
            })
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == imported && interner.resolve(callee) == linkage && arguments.count == 1
            })
        }
    }
}
