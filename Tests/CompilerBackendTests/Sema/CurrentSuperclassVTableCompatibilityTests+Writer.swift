@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension CurrentSuperclassVTableCompatibilityTests {
    @Test(arguments: [false, true])
    func writerSubclassRequiresRebuildWhenMarkerOwnsRangeSlot(legacyLayout: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = dir.appendingPathComponent("writer.kklib")
        let path = "/virtual/writer.kt"
        let producer = makeCompilationContext(
            inputs: [path], moduleName: "WriterFixture", emit: .library,
            outputPath: library.path, includeStdlib: false
        )
        _ = producer.sourceManager.addFile(path: path, contents: Data("""
        import java.io.Writer
        open class SlotControl : Writer() {
            open fun marker(): Int = 123
            override fun write(text: String) {}
            override fun flush() {}
            override fun close() {}
            override fun write(buffer: CharArray, offset: Int, length: Int) {}
        }
        """.utf8))
        try runToLowering(producer)
        try #require(producer.errorDiagnostics.isEmpty, "\(producer.errorDiagnostics)")
        let symbols = try #require(producer.sema?.symbols)
        let child = try #require(producer.symbol("SlotControl"))
        let marker = try #require(producer.symbol("SlotControl.marker"))
        let rangeWrite = try #require(symbols.children(of: child).first {
            symbols.functionSignature(for: $0)?.parameterTypes.count == 3
        })
        let layout = try #require(symbols.nominalLayout(for: child))
        #expect(layout.vtableSlots[rangeWrite] == 3)
        #expect(layout.vtableSlots[marker] == 4)
        if legacyLayout {
            var slots = layout.vtableSlots
            slots[marker] = 3
            slots[rangeWrite] = 4
            symbols.setNominalLayout(NominalLayout(
                objectHeaderWords: layout.objectHeaderWords, instanceFieldCount: layout.instanceFieldCount,
                instanceSizeWords: layout.instanceSizeWords, fieldOffsets: layout.fieldOffsets,
                vtableSlots: slots, itableSlots: layout.itableSlots,
                vtableSize: layout.vtableSize, itableSize: layout.itableSize, superClass: layout.superClass,
                pendingRuntimeExternalSlots: layout.pendingRuntimeExternalSlots
            ), for: child)
        }
        try CodegenPhase().run(producer)

        let userPath = "/virtual/use.kt"
        let consumer = makeCompilationContext(
            inputs: [userPath], searchPaths: [library.path], includeStdlib: false
        )
        _ = consumer.sourceManager.addFile(path: userPath, contents: Data("""
        import java.io.Writer
        fun marker(value: SlotControl): Int = value.marker()
        fun write(value: Writer, chars: CharArray) { value.write(chars, 0, 1) }
        """.utf8))
        try runSema(consumer)
        if !consumer.diagnostics.hasError {
            try BuildKIRPhase().run(consumer)
        }
        if legacyLayout {
            #expect(consumer.errorDiagnostics.map(\.code) == ["KSWIFTK-LIB-0040"])
            #expect(consumer.errorDiagnostics.first?.message.contains("SlotControl.marker") == true)
        } else {
            try #require(consumer.errorDiagnostics.isEmpty, "\(consumer.errorDiagnostics)")
            let sema = try #require(consumer.sema)
            let imported = try #require(consumer.symbol("SlotControl"))
            let importedMarker = try #require(consumer.symbol("SlotControl.marker"))
            #expect(sema.symbols.nominalLayout(for: imported)?.vtableSlots[importedMarker] == 4)
        }
    }
}
