#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AccessorSmartCastLibraryTests {
    @Test
    func propertyFromAnotherModuleIsNotSmartCastInsideAccessor() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Producer.kklib").path
        try withTemporaryFile(contents: """
        package producer
        open class Holder(val n: Int?)
        """) { path in
            let producer = makeCompilationContext(
                inputs: [path], moduleName: "Producer", emit: .library,
                outputPath: library, includeStdlib: false
            )
            try runToLowering(producer)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        }
        try withTemporaryFile(contents: """
        import producer.Holder
        class C : Holder(1) {
            val size: Int
                get() { return if (n != null) n else 0 }
        }
        """) { path in
            let consumer = makeCompilationContext(inputs: [path], searchPaths: [library], includeStdlib: false)
            try runSema(consumer)
            #expect(
                consumer.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"],
                "\(consumer.diagnostics.diagnostics)"
            )
        }
    }
}
#endif
